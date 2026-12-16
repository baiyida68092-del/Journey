#include <metal_stdlib>
using namespace metal;

/// 64-byte cache-line-aligned GPU vertex (exact match with SpatialUniverseEngine.swift).
struct UniversePointVertex {
    packed_float3 localPos;     // 12B: (x in -w/2..w/2, y in -h/2..h/2, z in -0.5..0.5)
    packed_float3 burstDir;     // 12B: radial trajectory for 2D -> 3D explosion
    packed_float3 normal;       // 12B: 3D surface normal from bilateral-snapped depth map
    float edgeConfidence;       //  4B: 1.0 on coherent surface, lower near steep depth cliffs
    packed_float4 color;        // 16B: sRGB + organic edge feather alpha
    float clusterIndex;         //  4B: >= 0 photo cluster, < 0 atmospheric dust mote
    float seed;                 //  4B: deterministic shimmer phase
};

struct ClusterUniform {
    float4 restPosScale;        // xyz = flat 2D pre-explosion plane pos, w = rest scale
    float4 universePosScale;    // xyz = architectural 3D ribbon pos, w = gallery scale
    float4 orientationParams;   // x = yaw, y = pitch, z = depthRelief, w = focusWeight
    float4 visualParams;        // x = alphaMultiplier, y = highlightPulse, z = isAIDepth, w = worldSplatPitch
};

struct UniverseUniforms {
    float4x4 viewProjection;
    float4 cameraPosTime;       // xyz = camera world pos, w = elapsed time
    float4 explosionParams;     // x = explosionProgress (0..1), y = shockwaveEnergy (0..1), z = focalPixels, w = focalDistance
    float4 styleParams;         // x = originalPeekBlend (0..1), y = reduceMotion (0/1), z = clusterCount, w = dprScale
};

struct UniversePointOut {
    float4 position [[position]];
    float4 color;
    float pointSize [[point_size]];
    float crispness;
    float bokehSoftness;
    float glint;
};

static float3x3 rotationY(float a) {
    float c = cos(a);
    float s = sin(a);
    return float3x3(
        float3( c, 0,  s),
        float3( 0, 1,  0),
        float3(-s, 0,  c)
    );
}

static float3x3 rotationX(float a) {
    float c = cos(a);
    float s = sin(a);
    return float3x3(
        float3(1,  0,  0),
        float3(0,  c, -s),
        float3(0,  s,  c)
    );
}

vertex UniversePointOut universePointVertex(
    uint vertexID [[vertex_id]],
    const device UniversePointVertex* vertices [[buffer(0)]],
    constant UniverseUniforms& u [[buffer(1)]],
    constant ClusterUniform* clusters [[buffer(2)]]
) {
    UniversePointVertex v = vertices[vertexID];
    UniversePointOut out;

    float time = u.cameraPosTime.w;
    float explode = clamp(u.explosionParams.x, 0.0, 1.0);
    float shock = clamp(u.explosionParams.y, 0.0, 1.0);
    float motionEnabled = 1.0 - u.styleParams.y;
    float dpr = max(1.0, u.styleParams.w);

    // Whisper-subtle darkroom atmospheric dust (gives architectural depth cue without cartoon stars)
    if (v.clusterIndex < 0.0) {
        float3 p = float3(v.localPos);
        if (motionEnabled > 0.5) {
            p.x += sin(time * 0.20 + v.seed * 6.2831) * 0.07;
            p.y += cos(time * 0.17 + v.seed * 5.1) * 0.05;
        }
        p *= (0.55 + 0.45 * explode);
        float4 clip = u.viewProjection * float4(p, 1.0);
        float dist = max(0.4, clip.w);
        float fade = smoothstep(0.6, 2.6, dist) * clamp(1.3 - dist * 0.055, 0.0, 1.0);
        out.position = clip;
        out.color = float4(v.color.rgb, v.color.a * explode * fade);
        out.pointSize = clamp((3.0 * dpr) / dist, 1.5, 4.4);
        out.crispness = 0.20;
        out.bokehSoftness = 0.65;
        out.glint = 0.0;
        return out;
    }

    int idx = int(v.clusterIndex);
    int maxIdx = max(0, int(u.styleParams.z) - 1);
    ClusterUniform c = clusters[clamp(idx, 0, maxIdx)];

    // Smooth cubic ease-out for the 2D -> 3D spatial burst
    float invE = 1.0 - explode;
    float eased = 1.0 - invE * invE * invE;

    // S-curve depth shaping: clear sculptural relief separating foreground subjects from distant backgrounds
    float rawZ = clamp(v.localPos.z, -0.5, 0.5);
    float normZ = rawZ + 0.5;
    float shapedZ = mix(rawZ, (normZ * normZ * (3.0 - 2.0 * normZ)) - 0.5, 0.50);

    float focus = c.orientationParams.w;
    float flattenFor2D = focus > 0.65 ? u.styleParams.x : 0.0;
    float depthRelief = c.orientationParams.z * (0.08 + 0.92 * eased) * mix(1.0, 0.05, flattenFor2D);
    float3 local = float3(v.localPos.x, -v.localPos.y, shapedZ * depthRelief);

    // Radial explosion trajectory that settles tightly into a cohesive volumetric photograph
    float burstEnvelope = sin(explode * 3.14159265) * (0.36 + 0.64 * shock);
    float3 burstOffset = float3(v.burstDir) * burstEnvelope * (0.64 + abs(shapedZ) * 1.12);

    float microAmp = motionEnabled * mix(0.0038, 0.0011, focus) * eased * (1.0 - flattenFor2D);
    float3 microDrift = float3(
        sin(time * 0.85 + v.seed * 11.0 + local.y * 3.0),
        cos(time * 0.78 + v.seed * 9.0 + local.x * 3.0),
        sin(time * 0.68 + v.seed * 13.0)
    ) * microAmp;

    float scale = mix(c.restPosScale.w, c.universePosScale.w, eased);
    float rotWeight = eased * mix(1.0, 0.15, flattenFor2D);
    float3x3 rot = rotationY(c.orientationParams.x * rotWeight) * rotationX(c.orientationParams.y * rotWeight);
    float3 center = mix(c.restPosScale.xyz, c.universePosScale.xyz, eased);

    float3 worldPos = center + (rot * (local * scale)) + burstOffset + microDrift;
    float4 clip = u.viewProjection * float4(worldPos, 1.0);
    float dist = max(0.24, clip.w);

    // 1. Optical Camera Depth-of-Field (Circle of Confusion) relative to active focal distance
    // Keeps the focused 3D sculpture razor-sharp while neighboring & distant sculptures bloom into subtle optical bokeh
    float focalDist = max(0.8, u.explosionParams.w);
    float rawCoC = abs(dist - focalDist) / max(0.9, dist);
    float coc = clamp((rawCoC - 0.18) * 1.15, 0.0, 1.0) * (1.0 - focus * 0.72);

    // 2. Adaptive Screen-Space Splat Sizing matched to sampling pitch + silhouette edge confidence
    float splatWorldPitch = max(0.0055, c.visualParams.w);
    float focalPixels = u.explosionParams.z;
    float projectedPitchPx = (splatWorldPitch * scale * focalPixels) / dist;

    // Tighten silhouette splats slightly on steep depth cliffs to prevent edge halos/bleeding
    float edgeTighten = mix(0.76, 1.04, clamp(v.edgeConfidence, 0.0, 1.0));
    float closeSeparation = smoothstep(0.55, 1.40, dist);
    float overlapFactor = mix(1.18, 1.68, closeSeparation) * mix(1.04, 1.12, focus) * edgeTighten;
    float bokehExpand = 1.0 + coc * 1.15;
    float computedSize = clamp(projectedPitchPx * overlapFactor * bokehExpand, 2.2 * dpr, 28.0 * dpr);

    // 3. Restrained Museum Key + Grazing Rim Lighting using real 3D bilateral surface normals
    float3 worldNormal = normalize(rot * float3(v.normal));
    float3 viewDir = normalize(u.cameraPosTime.xyz - worldPos);
    float3 keyLightDir = normalize(float3(0.32, 0.48, 0.82));

    float ndotl = clamp(dot(worldNormal, keyLightDir), 0.0, 1.0);
    float fresnelRim = pow(1.0 - clamp(abs(dot(worldNormal, viewDir)), 0.0, 1.0), 2.2);

    float3 rgb = float3(v.color.rgb);
    // Subtle directional sculptural modeling (~11% dynamic shading preserves true photographic tones while popping 3D relief)
    float reliefLighting = mix(0.92, 1.09, ndotl) * mix(0.91, 1.05, smoothstep(-0.45, 0.45, shapedZ));
    rgb *= mix(1.0, reliefLighting, eased);

    // Whisper-subtle cool gallery rim sheen on foreground ridges when orbiting
    float rimEnergy = fresnelRim * smoothstep(0.0, 0.45, shapedZ) * 0.11 * eased * focus;
    rgb += float3(0.74, 0.84, 1.0) * rimEnergy;

    // Explosion shockwave chromatic glint
    float3 shockTint = mix(float3(0.42, 0.68, 1.0), float3(0.68, 0.60, 1.0), v.seed);
    rgb = mix(rgb, shockTint, burstEnvelope * 0.26);

    // Energy-conserving optical bokeh attenuation + atmospheric corridor depth fade
    float bokehEnergyFade = 1.0 / (1.0 + coc * 1.05);
    float corridorFade = clamp(1.30 - dist * 0.048, 0.26, 1.0);
    float alpha = v.color.a * c.visualParams.x * mix(0.62, 1.0, v.edgeConfidence)
        * mix(corridorFade, 1.0, focus * 0.88) * bokehEnergyFade;

    // Smoothly soften focused sculpture when user peeks the crisp 2D original photo
    if (focus > 0.65) {
        alpha *= mix(1.0, 0.14, u.styleParams.x);
    }

    out.position = clip;
    out.color = float4(clamp(rgb, 0.0, 1.18), clamp(alpha, 0.0, 1.0));
    out.pointSize = computedSize;
    out.crispness = mix(0.84, 0.34, coc) * mix(0.82, 1.0, focus);
    out.bokehSoftness = coc;
    out.glint = burstEnvelope * 0.32 + c.visualParams.y * 0.15 + rimEnergy * 0.8;
    return out;
}

fragment float4 universePointFragment(
    UniversePointOut in [[stage_in]],
    float2 pointCoord [[point_coord]]
) {
    float2 centered = pointCoord * 2.0 - 1.0;
    float r2 = dot(centered, centered);
    if (r2 > 1.0) { discard_fragment(); }

    // Focused splats: crisp solid core + silky micro-feathered rim
    // Out-of-focus splats: subtle optical lens-blade bokeh ring lift near outer perimeter
    float innerEdge = in.crispness * 0.46;
    float disc = 1.0 - smoothstep(innerEdge, 1.0, r2);
    float bokehRing = in.bokehSoftness * smoothstep(0.32, 0.82, r2) * (1.0 - smoothstep(0.82, 1.0, r2)) * 0.24;
    float core = exp(-r2 * 5.0) * (0.06 + in.glint);

    float alpha = in.color.a * clamp(disc + bokehRing * 0.45, 0.0, 1.0);
    if (alpha < 0.025) { discard_fragment(); }

    float3 finalRGB = in.color.rgb * (0.98 + core + bokehRing * 0.35);
    return float4(finalRGB * alpha, alpha);
}

#include <metal_stdlib>
using namespace metal;

struct PassageFrame {
    float4x4 projection;
    float4 geometry;
    float4 viewport;
    float4 focus;
    float4 pointer;
    float4 detail;
};

constexpr sampler photoSampler(coord::normalized, address::clamp_to_edge, filter::linear);
static float hashPassage(uint i) {
    i ^= i >> 16;
    i *= 0x7feb352du;
    i ^= i >> 15;
    i *= 0x846ca68bu;
    i ^= i >> 16;
    return float(i & 0x00ffffffu) * (1.f / 16777216.f);
}

static float3 unprojectPhoto(float2 uv, float z, constant PassageFrame &f) {
    float distance = 1.f / (1.f + (z - .5f) * f.geometry.z);
    return float3((uv - .5f) * float2(2, -2) * f.geometry.xy, 1) * distance;
}

static float borderDistance(float2 uv) {
    float2 d = min(uv, 1.f - uv);
    return min(d.x, d.y);
}

// Clear the particles from the chosen point outwards. The front is a function of
// travel, so it also reverses exactly when the user scrolls back out.
static float2 developingFront(float2 uv, constant PassageFrame &f) {
    float2 normalized = f.geometry.xy / max(f.geometry.x, f.geometry.y);
    float radial = length((uv - f.focus.xy) * normalized);
    float lead = (f.focus.z - .43f) * 2.02f - radial;
    float enabled = smoothstep(.43f, .49f, f.focus.z) * f.pointer.w;
    float cleared = smoothstep(-.08f, .10f, lead);
    float crest = 1.f - smoothstep(.005f, .108f, abs(lead));
    return float2(cleared, crest) * enabled;
}

struct PassageBackdrop {
    float4 position [[position]];
    float2 uv;
};

vertex PassageBackdrop passageBackdrop(uint id [[vertex_id]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    return { float4(uv * float2(2, -2) + float2(-1, 1), .999, 1), uv };
}

fragment half4 passageLight(PassageBackdrop in [[stage_in]],
                              texture2d<half> ambient [[texture(2)]],
                              constant PassageFrame &f [[buffer(0)]]) {
    float2 p = in.uv - .5f;
    float falloff = 1.f - smoothstep(.1f, .72f, length(p * float2(1, .97)));
    half3 rgb = ambient.sample(photoSampler, .5f + .58f * p).rgb;
    half3 base = half3(.024h, .026h, .034h);
    half3 glow = rgb * rgb * half(.07f + .32f * f.geometry.w);
    return half4(base + glow * half(falloff), 1.h);
}

struct PassageSurface {
    float4 position [[position]];
    float2 uv;
    float z;
    float2 farUV;
    float discontinuity;
};

// Each grid cell samples its four corners. A depth jump gets a second, far-side
// texture coordinate so newly visible edges don't extrude the foreground colour.
vertex PassageSurface passageMesh(uint id [[vertex_id]],
                                   constant PassageFrame &f [[buffer(0)]],
                                   texture2d<float> depth [[texture(1)]]) {
    uint cell = id / 6;
    uint width = uint(f.detail.x);
    float2 pitch = 1.f / f.detail.xy;
    float2 lo = float2(cell % width, cell / width) * pitch;
    float2 hi = lo + pitch;
    uint tri = id % 6;
    float2 uv = float2(tri == 1 || tri == 4 || tri == 5 ? hi.x : lo.x,
                       tri == 2 || tri == 3 || tri == 5 ? hi.y : lo.y);
    float4 z = float4(depth.sample(photoSampler, lo, level(0)).r,
                      depth.sample(photoSampler, float2(hi.x, lo.y), level(0)).r,
                      depth.sample(photoSampler, float2(lo.x, hi.y), level(0)).r,
                      depth.sample(photoSampler, hi, level(0)).r);
    float d = tri == 0 ? z.x : (tri == 1 || tri == 4 ? z.y : (tri == 5 ? z.w : z.z));
    float farZ = min(min(z.x, z.y), min(z.z, z.w));
    float nearZ = max(max(z.x, z.y), max(z.z, z.w));
    float2 slope = float2(z.x + z.z - z.y - z.w, z.x + z.y - z.z - z.w);
    float2 edge = slope * rsqrt(dot(slope, slope) + .00001f);
    float2 farUV = uv + edge * pitch * (1.3f + 2.f * (nearZ - farZ));
    float4 clip = f.projection * float4(unprojectPhoto(uv, d, f), 1);
    return { clip, uv, d, farUV, smoothstep(.036f, .13f, nearZ - farZ) };
}

fragment half4 passageTexture(PassageSurface in [[stage_in]],
                                constant PassageFrame &f [[buffer(0)]],
                                texture2d<half> photo [[texture(0)]],
                                texture2d<float> depth [[texture(1)]]) {
    float2 wave = developingFront(in.uv, f);
    float cloud = f.geometry.w * (1.f - wave.x);
    float edge = borderDistance(in.uv);
    half4 image = photo.sample(photoSampler, in.uv);
    float coverage = 1.f;
    if (in.discontinuity > 0.f && f.geometry.z > .001f) {
        float source = depth.sample(photoSampler, in.uv, level(0)).r;
        float exposed = smoothstep(.018f, .093f, abs(source - in.z)) * in.discontinuity;
        float background = depth.sample(photoSampler, in.farUV, level(0)).r;
        float useFar = exposed * smoothstep(0.f, .04f, source - background);
        image.rgb = mix(image.rgb, photo.sample(photoSampler, in.farUV, level(0)).rgb, half(useFar));
        coverage -= cloud * exposed * .95f;
    }

    // Between the two photographic endpoints, break the edges open into grains.
    float plume = smoothstep(0.f, .089f, edge);
    float2 delta = (in.position.xy - f.pointer.xy * f.viewport.xy) / f.viewport.y;
    float touch = (1.f - smoothstep(.01f, .125f, length(delta))) * f.pointer.z;
    float body = mix(.42f, .58f, in.z) * plume;
    body = mix(body, .96f, touch);
    float alpha = coverage * mix(1.f, body, cloud) * float(image.a);
    if (alpha < .018f) discard_fragment();
    alpha *= 1.f - .75f * f.detail.z;
    return half4(image.rgb * half(alpha), half(alpha));
}

struct PassageGrain {
    float4 position [[position]];
    half4 color;
    float diameter [[point_size]];
    half luminous;
};

vertex PassageGrain passagePoints(uint id [[vertex_id]],
                                    constant PassageFrame &f [[buffer(0)]],
                                    texture2d<half> photo [[texture(0)]],
                                    texture2d<float> depth [[texture(1)]]) {
    uint width = uint(f.viewport.z);
    float2 cell = float2(id % width, id / width);
    float3 seed = float3(hashPassage(id * 3 + 1), hashPassage(id * 3 + 2), hashPassage(id * 3 + 3));
    float2 uv = (cell + .5f + .86f * (seed.xy - .5f)) / f.viewport.zw;
    float d = depth.sample(photoSampler, uv, level(0)).r;
    float3 p = unprojectPhoto(uv, d, f);
    float2 frontWave = developingFront(uv, f);
    float cloud = f.geometry.w;
    float time = f.focus.w * f.pointer.w;
    float edge = 1.f - smoothstep(.001f, .091f, borderDistance(uv));
    float band = sin(uv.y * 13.f + d * 9.f - time * .42f) * .5f + .5f;
    float disperse = smoothstep(.98f - edge * .55f, 1.f, seed.z);
    float fly = disperse * (.23f + edge * .96f) * cloud;
    float2 outward = normalize(uv - .5f + .0001f);
    float angle = 6.283185f * seed.x + time * .32f;
    float2 drift = outward * (.19f + seed.y * .43f) + float2(cos(angle), sin(angle)) * .22f;
    drift.y += (band - .5f) * .45f;
    p.xy += drift * float2(1, -1) * f.geometry.xy * p.z * fly;
    p.z -= fly * (.055f + .215f * seed.y);
    float crest = frontWave.y * cloud;
    float2 direction = uv - f.focus.xy;
    direction *= rsqrt(dot(direction, direction) + .0002f);
    p.xy += direction * float2(1, -1) * f.geometry.xy * (.055f * crest * seed.y);
    p.z -= crest * (.012f + .081f * seed.z);
    // On a dwell entry the grains carry the cursor's radial impulse into the depth field.
    float arrival = f.detail.z * f.detail.z;
    p.xy += direction * float2(1, -1) * f.geometry.xy * (arrival * (.025f + .31f * seed.z));
    p.z -= arrival * (.035f + .12f * seed.x);
    float4 q = f.projection * float4(p, 1);
    float2 screen = (q.xy / q.w) * float2(.5f, -.5f) + .5f;
    float2 delta = (screen - f.pointer.xy) * float2(f.viewport.x / f.viewport.y, 1);
    float radius = length(delta);
    float touch = (1.f - smoothstep(.012f, .12f, radius)) * f.pointer.z;
    float2 wave = (screen - f.pointer.xy) * touch * .78f;
    q.xy += wave * float2(2, -2) * q.w;
    // Keep regular samples on the textured surface while detached grains occlude each other.
    q.z -= .00053f * q.w;
    half4 color = photo.sample(photoSampler, uv, level(0));
    float illumination = .34f * arrival + (.81f + seed.y * .42f) + fly * .45f + .38f * touch + .45f * crest;
    float front = smoothstep(.02f, .73f, d);
    float diameter = f.viewport.y * f.geometry.y * 3.45f * p.z / (q.w * f.viewport.w);
    diameter *= (.67f + .62f * seed.x) * (1.08f - .44f * edge + .21f * front);
    float sparkle = smoothstep(.93f, 1.f, seed.y) * (.52f + .48f * sin(time * 1.35f + seed.x * 25.f));
    float bokeh = disperse * (.23f + sparkle * 1.25f);
    diameter *= (1.f + bokeh * 2.1f);
    float alpha = (.87f + front * .11f) * (1.f - edge * .37f) * (1.f - .33f * disperse);
    alpha *= (1.f - touch) * cloud * (1.f - frontWave.x) * float(color.a);
    half3 rgb = color.rgb * half(illumination) + half3(.13h, .1h, .07h) * half(sparkle + bokeh + crest * seed.z);
    return {q, half4(rgb, half(alpha)), clamp(diameter, 1.15f, 17.f * f.detail.w), half(bokeh)};
}

fragment half4 passageGrainLight(PassageGrain in [[stage_in]], float2 coord [[point_coord]]) {
    float2 p = coord * 2.f - 1.f;
    float r2 = dot(p, p);
    if (r2 > 1.f) discard_fragment();
    half a = half(1.f - smoothstep(.15f, .99f, r2));
    a *= in.color.a * mix(1.h, exp(-half(r2) * 3.2h), min(1.h, in.luminous));
    if (a < .01h) discard_fragment();
    return half4(in.color.rgb * a, a);
}

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// Smooth 2D value noise helper for organic Gemini-inspired optical light caustics.
static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float smoothNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/// Restrained Gemini-inspired optical light field:
/// Soft circular energy vessels + an asymmetric leading highlight that diffuses smoothly into the darkroom canvas.
[[ stitchable ]] half4 chromaticAtmosphere(
    float2 position,
    half4 surface,
    float2 size,
    float progress,
    float2 focus,
    half4 photograph,
    half4 iris,
    half4 plum,
    half4 teal,
    float intensity
) {
    if (size.x <= 1.0 || size.y <= 1.0) { return half4(0); }

    float2 uv = position / size;
    float aspect = size.x / max(size.y, 1.0);
    float bloom = sin(clamp(progress, 0.0, 1.0) * 3.14159265);

    // Gentle organic drift so the light feels alive rather than rigid.
    float n1 = smoothNoise(uv * 1.85 + focus * 0.7) - 0.5;
    float n2 = smoothNoise(uv * 3.1 - focus * 0.45 + 3.7) - 0.5;
    float2 drifted = uv + float2(n1, n2) * 0.035;

    // 1. Directional leading ribbon (sharp-ish soft core diffusing into an ethereal tail)
    float2 point = drifted - focus;
    point.x -= bloom * 0.075;
    float curve = point.y + 0.11 * sin(point.x * 4.6 + 0.7) - 0.06 * n1;
    float frontFalloff = point.x > 0.0 ? 28.0 : 3.8;
    float ribbon = exp(-point.x * point.x * frontFalloff - curve * curve * 15.0);

    // 2. Three soft circular Gemini light vessels (spherical diffusion, never harsh bands)
    float2 v1 = (drifted - float2(0.18 + focus.x * 0.12, 0.22)) * float2(aspect * 0.72, 1.0);
    float2 v2 = (drifted - float2(0.82 - focus.x * 0.08, 0.34)) * float2(aspect * 0.78, 1.0);
    float2 v3 = (drifted - float2(0.46, 0.84)) * float2(aspect * 0.65, 1.0);
    float orb1 = exp(-dot(v1, v1) * 3.2);
    float orb2 = exp(-dot(v2, v2) * 3.6);
    float orb3 = exp(-dot(v3, v3) * 2.9);

    // 3. Harmonious luminous blend: photo color anchors the mood, Gemini iris/teal/plum add breathable sophistication
    half3 leadingColor = mix(iris.rgb, teal.rgb, half(smoothstep(-0.28, 0.32, -curve + n2 * 0.25)));
    half3 tailColor = mix(plum.rgb, photograph.rgb, half(0.48 + 0.18 * n1));
    half3 ribbonColor = mix(tailColor, leadingColor, half(smoothstep(-0.42, 0.18, point.x)));

    half3 vesselColor = (photograph.rgb * half(orb1 * 0.56)
                         + iris.rgb * half(orb2 * 0.42)
                         + mix(teal.rgb, plum.rgb, half(0.5 + n1 * 0.4)) * half(orb3 * 0.36));

    float vesselWeight = orb1 * 0.28 + orb2 * 0.22 + orb3 * 0.18;
    float ribbonWeight = ribbon * (0.28 + 0.12 * bloom);

    half3 combined = mix(vesselColor / half(max(vesselWeight, 0.001)), ribbonColor, half(clamp(ribbon * 0.78, 0.0, 0.82)));
    float grain = (hash21(position) - 0.5) * 0.008;
    float opacity = (ribbonWeight + vesselWeight * 0.62 + grain) * intensity;

    half alpha = half(clamp(opacity, 0.0, 0.62)) * surface.a;
    return half4(combined * alpha, alpha);
}

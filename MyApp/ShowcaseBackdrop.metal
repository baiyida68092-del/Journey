#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float hash21_sb(float2 p) {
    p = fract(p * float2(234.34, 435.345));
    p += dot(p, p + 34.23);
    return fract(p.x * p.y);
}

static float noise2D_sb(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21_sb(i);
    float b = hash21_sb(i + float2(1.0, 0.0));
    float c = hash21_sb(i + float2(0.0, 1.0));
    float d = hash21_sb(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/// Boosts dull/muddy olive-brown photo tones into crisp, luminous editorial hues
/// so the showcase backdrop always carries energy and depth instead of looking dim or brownish.
static half3 refineEditorialTint(half3 rgb) {
    float3 c = float3(rgb);
    float maxC = max(c.r, max(c.g, c.b));
    float minC = min(c.r, min(c.g, c.b));
    float luma = dot(c, float3(0.299, 0.587, 0.114));

    // Gently lift chroma away from gray
    float3 vivid = mix(float3(luma), c, 1.45);
    // Cool down muddy yellow-brown shadows (high R+G, low B) toward refined slate-indigo / violet-blue
    float brownness = clamp((vivid.r + vivid.g) * 0.5 - vivid.b, 0.0, 1.0) * smoothstep(0.55, 0.12, maxC - minC);
    float3 coolAnchor = float3(0.32, 0.46, 0.92);
    float3 refined = mix(vivid, coolAnchor, brownness * 0.68);
    // Keep brightness balanced so light folds glow without washing out white typography
    refined = clamp(refined * 0.88 + float3(0.06, 0.08, 0.16), 0.08, 0.95);
    return half3(refined);
}

/// ReactBits-inspired Silk + Grainient + Micro Dot-Matrix backdrop shader.
/// Produces a crisp obsidian-indigo canvas with flowing satin light folds, tactile film grain,
/// and an architectural dot-grid that illuminates gently inside the optical highlights.
[[ stitchable ]] half4 showcaseBackdrop(
    float2 position,
    half4 surface,
    float2 size,
    float time,
    half4 photoAccent,
    float intensity
) {
    if (size.x <= 1.0 || size.y <= 1.0) { return half4(0); }

    float2 uv = position / size;
    float aspect = size.x / max(size.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0);

    // 1. Deep obsidian-sapphire base (crisp, never muddy brown/yellow)
    half3 deepBase = half3(0.036, 0.044, 0.072);
    half3 midNoir  = half3(0.062, 0.076, 0.128);

    // 2. Flowing Silk folds (inspired by ReactBits Silk + Grainient)
    float t = time * 0.24;
    float warp1 = noise2D_sb(p * 1.9 + float2(t, -t * 0.6));
    float warp2 = noise2D_sb(p * 3.1 + float2(-t * 0.5, warp1 * 1.4));
    float foldCoord = p.x * 2.35 + p.y * 1.15 + warp1 * 1.55 + sin(p.y * 2.6 - t) * 0.35;
    float silkWave = 0.5 + 0.5 * sin(foldCoord * 2.2 + warp2 * 1.6);
    float satinCrest = pow(clamp(silkWave, 0.0, 1.0), 2.4);

    // Three luminous optical vessels: refined photo hue + cool cobalt-indigo + crisp aurora cyan/violet
    half3 heroTint = refineEditorialTint(photoAccent.rgb);
    half3 electricBlue = half3(0.30, 0.56, 0.98);
    half3 irisViolet   = half3(0.54, 0.42, 0.96);
    half3 crispCyan    = half3(0.22, 0.78, 0.82);

    float orbA = exp(-dot((uv - float2(0.18 + sin(t) * 0.06, 0.18)) * float2(aspect * 0.75, 1.0),
                          (uv - float2(0.18 + sin(t) * 0.06, 0.18)) * float2(aspect * 0.75, 1.0)) * 2.6);
    float orbB = exp(-dot((uv - float2(0.84 - cos(t * 0.8) * 0.05, 0.24)) * float2(aspect * 0.8, 1.0),
                          (uv - float2(0.84 - cos(t * 0.8) * 0.05, 0.24)) * float2(aspect * 0.8, 1.0)) * 2.9);
    float orbC = exp(-dot((uv - float2(0.50, 0.82)) * float2(aspect * 0.65, 1.0),
                          (uv - float2(0.50, 0.82)) * float2(aspect * 0.65, 1.0)) * 2.4);

    half3 color = mix(deepBase, midNoir, half(clamp(uv.y * 0.65 + satinCrest * 0.35, 0.0, 1.0)));
    color += heroTint * half(orbA * 0.44 * intensity);
    color += mix(electricBlue, irisViolet, half(warp1)) * half(orbB * 0.34 * intensity);
    color += mix(crispCyan, heroTint, half(0.55)) * half(orbC * 0.22 * intensity);
    color += mix(electricBlue, half3(0.88, 0.92, 1.0), half(0.45)) * half(satinCrest * 0.16 * intensity);

    // 3. Architectural Micro Dot-Matrix (inspired by ReactBits Dot Grid)
    // Subtle precision dots that catch light inside the silk crests and fade naturally in shadows
    float gridSpacing = 18.0;
    float2 cellUV = fract(position / gridSpacing) - 0.5;
    float dotDist = length(cellUV * gridSpacing);
    float dotMask = 1.0 - smoothstep(0.65, 1.35, dotDist);
    float dotEnergy = (0.045 + satinCrest * 0.11 + (orbA + orbB) * 0.07) * intensity;
    color += half3(0.76, 0.85, 1.0) * half(dotMask * dotEnergy);

    // 4. Fine Tactile Optical Film Grain (inspired by ReactBits Grainient)
    float grain = (hash21_sb(floor(position) + fract(time) * 13.0) - 0.5) * 0.032;
    color = clamp(color + half3(grain), half3(0.0), half3(1.0));

    // Gentle bottom legibility vignette so the photo reel pops cleanly
    float bottomShade = smoothstep(0.35, 1.0, uv.y) * 0.22;
    color *= half(1.0 - bottomShade);

    return half4(color, surface.a);
}

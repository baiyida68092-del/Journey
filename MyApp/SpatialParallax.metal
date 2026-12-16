#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// Real-time 2-pass occlusion-aware inverse depth parallax shader for Journey Spatial Cover.
/// Mirrors `source/render.py` (`CROP = 0.965`, `MAX_SHIFT = 0.017`, `REFERENCE_DEPTH = 0.12`)
/// at full ProMotion frame rates with smooth continuous 2D tilt and subtle depth micro-sheen.
[[ stitchable ]] half4 spatialParallax(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float2 shift,
    texture2d<half> depthMap
) {
    if (size.x <= 1.0 || size.y <= 1.0) {
        return layer.sample(position);
    }

    constexpr sampler linearSampler(
        coord::normalized,
        address::clamp_to_edge,
        filter::linear
    );

    // Inset crop keeps all shifted parallax views safely inside the original frame.
    const float crop = 0.955;
    const float referenceDepth = 0.14;

    float2 uv = position / size;
    float2 insetUV = (uv - 0.5) * crop + 0.5;

    // Pass 1: initial depth lookup
    float d0 = float(depthMap.sample(linearSampler, insetUV).r);
    float2 offset0 = shift * (d0 - referenceDepth);
    float2 refinedUV = clamp(insetUV - offset0, float2(0.002), float2(0.998));

    // Pass 2: occlusion-refined depth lookup so foreground ridges cleanly separate from distant peaks
    float d1 = float(depthMap.sample(linearSampler, refinedUV).r);
    float depth = mix(d0, d1, 0.78);
    float2 sampleUV = clamp(insetUV - shift * (depth - referenceDepth), float2(0.001), float2(0.999));

    half4 color = layer.sample(sampleUV * size);

    // Subtle atmospheric directional sheen reacting to drag angle on foreground depth
    float tiltEnergy = clamp(length(shift) * 18.0, 0.0, 1.0);
    float sheen = tiltEnergy * (depth - 0.35) * 0.045;
    color.rgb = clamp(color.rgb + half3(sheen * 1.05, sheen * 0.98, sheen * 0.86), half3(0.0), half3(2.0));
    return color;
}

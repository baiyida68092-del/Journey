#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// Codrops InfiniteAutoScrollingGallery inspired GPU velocity-bend shader.
/// Curves each photo plane organically along a sine arc proportional to scroll velocity,
/// with subtle optical edge depth when flinging fast, returning to pixel-sharp stillness at rest.
[[ stitchable ]] half4 infiniteGalleryWarp(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float velocity
) {
    if (size.x <= 1.0 || size.y <= 1.0) {
        return layer.sample(position);
    }

    float2 uv = position / size;
    float clampedVel = clamp(velocity, -1.0, 1.0);
    float energy = abs(clampedVel);

    // Classic Codrops parabolic / sine arch displacement along the horizontal span
    float arch = sin(clamp(uv.x, 0.0, 1.0) * 3.14159265);
    float yBend = arch * clampedVel * size.y * 0.068;

    // Subtle inward perspective pinch at high scroll speed
    float xPinch = (uv.x - 0.5) * energy * 0.024 * sin(clamp(uv.y, 0.0, 1.0) * 3.14159265);
    float2 samplePos = float2(
        clamp(position.x + xPinch * size.x, 0.5, size.x - 0.5),
        clamp(position.y + yBend, 0.5, size.y - 0.5)
    );

    if (energy < 0.08) {
        return layer.sample(samplePos);
    }

    // Restrained optical dispersion along the motion axis only during fast flings
    float dispersion = energy * 1.65;
    half r = layer.sample(float2(samplePos.x, clamp(samplePos.y - dispersion, 0.5, size.y - 0.5))).r;
    half4 center = layer.sample(samplePos);
    half b = layer.sample(float2(samplePos.x, clamp(samplePos.y + dispersion, 0.5, size.y - 0.5))).b;

    return half4(r, center.g, b, center.a);
}

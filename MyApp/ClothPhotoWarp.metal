#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// Codrops ClothCarousel inspired supple fabric-inertia distortion shader.
/// Gives each gliding photo card a tactile cloth-like flex along its motion axis
/// with a restrained satin highlight across the fold, returning to razor-sharp flatness at rest.
[[ stitchable ]] half4 clothCarouselWarp(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float velocity,
    float phase
) {
    if (size.x <= 1.0 || size.y <= 1.0) {
        return layer.sample(position);
    }

    float2 uv = position / size;
    float vel = clamp(velocity, -1.0, 1.0);
    float energy = abs(vel);

    if (energy < 0.012) {
        return layer.sample(position);
    }

    // Supple cloth wave: center of the fabric lags slightly behind edges during horizontal motion
    float verticalArch = sin(clamp(uv.y, 0.0, 1.0) * 3.14159265);
    float ripple = sin(uv.x * 5.2 - phase * 2.2) * 0.28 + 0.72;
    float xShift = verticalArch * ripple * vel * size.x * 0.055;
    float yPinch = (uv.y - 0.5) * sin(clamp(uv.x, 0.0, 1.0) * 3.14159265) * energy * size.y * 0.022;

    float2 samplePos = float2(
        clamp(position.x + xShift, 0.5, size.x - 0.5),
        clamp(position.y + yPinch, 0.5, size.y - 0.5)
    );

    half4 color = layer.sample(samplePos);

    // Subtle fabric fold specular sheen proportional to cloth flexure
    float foldHighlight = verticalArch * sin(uv.x * 3.14159265) * energy * 0.045;
    color.rgb = clamp(color.rgb + half3(foldHighlight), half3(0.0), half3(2.0));
    return color;
}

#include <CoreImage/CoreImage.h>
using namespace metal;

[[stitchable]] float4 journeyHighlightExpansion(coreimage::sample_t sample, float strength, float nativeScale)
{
    float4 rgba = sample;
    if (rgba.a <= 0.00001f) { return rgba; }
    float3 rgb = rgba.rgb / rgba.a;
    float luminance = dot(max(rgb, 0.0f), float3(0.22897f, 0.69174f, 0.07929f));
    // The shoulder starts above middle tones in extended linear Display P3.
    float shoulder = smoothstep(0.58f, 1.0f, luminance);
    float overWhite = max(luminance - 1.0f, 0.0f) / max(luminance, 0.00001f);
    rgba.rgb *= 1.0f + 0.62f * clamp(strength, 0.0f, 1.0f) * shoulder + overWhite * (nativeScale - 1.0f);
    return rgba;
}

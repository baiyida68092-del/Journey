#include <metal_stdlib>
using namespace metal;

struct GalleryField {
    float4 view, tile, image, cursor, grid, trailCount;
};

constexpr sampler gallerySampler(coord::normalized, address::clamp_to_edge, filter::linear);

static float seedOf(uint v) {
    v ^= v >> 16; v *= 0x7feb352du;
    v ^= v >> 15; v *= 0x846ca68bu;
    v ^= v >> 16;
    return float(v & 0x00ffffff) / 16777216.f;
}

static float4 clipPoint(float2 p, constant GalleryField &g) {
    return float4(p / g.view.xy * float2(2, -2) + float2(-1, 1), 0, 1);
}

static float cloudRadius(constant GalleryField &g) {
    float t = g.cursor.z;
    return 12.f + 23.f * t + min(162.f, min(g.tile.z, g.tile.w) * .44f) * t * t;
}

static float edgeOfPhoto(float2 p, constant GalleryField &g) {
    float2 d = abs(p - g.tile.xy - g.tile.zw * .5f) - g.tile.zw * .5f + g.grid.z;
    return length(max(d, 0.f)) + min(0.f, max(d.x, d.y)) - g.grid.z;
}

struct FieldVertex { float4 position [[position]]; };

vertex FieldVertex galleryAperture(uint id [[vertex_id]], constant GalleryField &g [[buffer(0)]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    return { clipPoint(uv * g.view.xy, g) };
}

// A soft hollow under the lifted grains keeps their original colours visible
// on snow, pale skies and other bright surfaces. Away from the cursor alpha is zero.
fragment half4 galleryGlow(FieldVertex in [[stage_in]], constant GalleryField &g [[buffer(0)]],
                            texture2d<half> image [[texture(0)]]) {
    float2 p = in.position.xy / g.view.z;
    float t = g.cursor.z, b = g.cursor.w;
    float2 v = p - g.cursor.xy;
    float r = length(v);
    float radius = cloudRadius(g);
    float d = r / radius;
    if (b == 0 && d > 2.1f) discard_fragment();
    float pulse = .94f + .06f * sin(g.view.w * 5.f);
    float wave = smoothstep(0.f, .65f, b);
    float2 uv = (g.cursor.xy - g.image.xy) / g.image.zw;
    float3 light = float3(image.sample(gallerySampler, uv).rgb);
    light = mix(float3(.67f,.85f,1.f), light, .38f);
    float inside = 1.f - smoothstep(-1.f, 1.f, edgeOfPhoto(p,g));
    float veil = (1.f - smoothstep(.52f, 1.14f, d)) * (.14f + .74f * t) * inside;
    float dim = max(veil, .94f * wave);
    float haze = (1.f - smoothstep(.02f, 1.95f, d)) * (.08f + .26f * t) * pulse;
    float core = exp(-r / (5.f + t*t * 18.f)) * (.19f + .8f*t*t);
    float flare = (1.f - smoothstep(0.f, .65f, b)) * (haze + core);
    float alpha = max(dim, min(1.f, flare));
    float3 color = float3(.024f,.034f,.057f) * dim + light * flare;
    return half4(half3(min(color, alpha)), half(alpha)) * half(g.grid.w);
}

struct GalleryGrain {
    float4 position [[position]];
    half4 color;
    float diameter [[point_size]];
    half glow;
};

vertex GalleryGrain galleryGrains(uint id [[vertex_id]], constant GalleryField &g [[buffer(0)]],
                                    constant float4 *trace [[buffer(1)]],
                                    texture2d<half> image [[texture(0)]]) {
    uint count = uint(g.grid.x * g.grid.y);
    float3 seed = float3(seedOf(id*3+1), seedOf(id*3+2), seedOf(id*3+3));
    float t = g.cursor.z, b = g.cursor.w, time = g.view.w;
    float2 p, source;
    float diameter, alpha, glint;
    float2 uv;
    if (id >= count) {
        float4 knot = trace[(id - count) / 12];
        float life = saturate((time - knot.z) / g.trailCount.y);
        float a = (seed.x + knot.w) * 6.283185f;
        float2 ray = float2(cos(a), sin(a));
        source = knot.xy + ray * seed.y * 8.f;
        p = source + ray * (2.f + (1.f - (1.f-life)*(1.f-life)) * (6.f + seed.z * 21.f));
        p.y -= life * life * 13.f;
        uv = (source - g.image.xy) / g.image.zw;
        diameter = 1.35f + 2.4f * seed.z;
        alpha = (1.f - life * life) * (.46f + seed.y * .5f);
        glint = .3f + .7f * seed.y;
    } else {
        float2 cell = float2(id % uint(g.grid.x), id / uint(g.grid.x));
        float2 local = (cell + .5f + .84f * (seed.xy - .5f)) / g.grid.xy;
        source = g.tile.xy + local * g.tile.zw;
        float2 delta = source - g.cursor.xy;
        float distance = length(delta);
        float d = distance / cloudRadius(g);
        if ((b == 0 && d > 1.25f) || edgeOfPhoto(source,g) > 0)
            return {float4(2,2,0,1), half4(0), 1.f, 0.h};
        uv = (source - g.image.xy) / g.image.zw;
        float2 normal = delta * rsqrt(dot(delta,delta) + .5f);
        float2 tangent = float2(-normal.y,normal.x);
        float angle = seed.z * 6.283185f + time * (1.f + seed.x);
        float motion = sin(angle);
        float energy = t*t;
        float lift = (.35f + .65f*seed.y) * (1.3f + energy * 8.f);
        float outlier = smoothstep(.86f, 1.f, seed.z);
        float drift = (4.f + 30.f*energy) * outlier;
        // Close grains cross the rim at different speeds, with a little transverse curl.
        p = source + normal * (lift + drift * (.65f + .35f*motion))
                   + tangent * (motion * (1.2f + t * 4.f) + drift * .45f);
        float presence = (1.f - smoothstep(.58f,1.24f,d)) * (.62f + .38f*t);
        float ignition = smoothstep(0.f, .28f, b);
        alpha = mix(presence, .97f, ignition);
        glint = (.05f + outlier * .78f + .14f*t) * (.75f + motion * .25f);
        diameter = 1.25f + 1.6f * seed.x + glint * 1.1f;
        if (b > 0) {
            // Accelerate along a ray from the chosen pixel, then resolve into the
            // fitted, uncropped composition used by the 3D camera.
            float fit = .785f * min(g.view.x / g.image.z, g.view.y / g.image.w);
            float2 landing = g.view.xy * float2(.5f,.4725f) + (uv - .5f) * g.image.zw * fit;
            float progress = smoothstep(.10f,.99f,b);
            float kick = sin(3.14159265f * pow(b,.83f));
            float depth = .16f + seed.z * seed.z * 1.34f;
            float amplitude = min(240.f, min(g.view.x,g.view.y) * .31f) * kick * depth;
            float2 impulse = normal + tangent * (seed.y - .45f) * .72f;
            p = mix(p, landing, progress) + impulse * amplitude;
            diameter *= 1.f + kick * depth * .83f + .6f * progress;
            glint += .48f * kick + .15f * (1.f - progress);
        }
    }
    half3 pixel = image.sample(gallerySampler, uv, level(0)).rgb;
    half3 highlight = mix(half3(.69h,.88h,1.h),half3(1.h,.89h,.68h),half(seed.x));
    half3 color = min(half3(1.h), pixel * half(1.14f + .16f*t) + highlight * half(glint));
    return {clipPoint(p,g), half4(color,half(alpha * g.grid.w)), diameter * g.view.z, half(saturate(glint))};
}

fragment half4 gallerySpark(GalleryGrain in [[stage_in]], float2 coord [[point_coord]]) {
    float2 p = coord * 2.f - 1.f;
    float r2 = dot(p,p);
    if (r2 > 1.f) discard_fragment();
    half a = half(1.f - smoothstep(.17f, 1.f, r2)) * in.color.a;
    a = mix(a, a * half(exp(-r2*2.1f)), in.glow * .54h);
    return half4(in.color.rgb * a,a);
}

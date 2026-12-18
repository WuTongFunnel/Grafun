// Each level occupies the lower-left viewport of a recycled full-size target.
// Clamp to texel centers so bilinear filtering never reads stale G-buffer data.
vec3 gfBloomTap(sampler2D src, vec2 p, vec2 extent, vec2 invSize) {
    vec2 uv = clamp(p, vec2(0.5), extent - 0.5) * invSize;
    return clamp(textureLod(src, uv, 0.0).rgb, vec3(0.0), vec3(65504.0));
}

vec3 gfBloomDown13(sampler2D src, vec2 uv, int divisor) {
    vec2 size = vec2(textureSize(src, 0));
    vec2 extent = max(floor(size / float(divisor)), vec2(1.0));
    vec2 invSize = 1.0 / size;
    // Keep the 2:1 sampling grid aligned even if the viewport was rounded down.
    vec2 p = uv * (size / float(divisor));
    vec3 total = 4.0 * gfBloomTap(src, p, extent, invSize);
    for (int i = -1; i <= 1; i += 2) {
        total += 2.0 * gfBloomTap(src, p + vec2(i * 2, 0), extent, invSize);
        total += 2.0 * gfBloomTap(src, p + vec2(0, i * 2), extent, invSize);
        for (int j = -1; j <= 1; j += 2) {
            vec2 d = vec2(i, j);
            total += 4.0 * gfBloomTap(src, p + d, extent, invSize);
            total += gfBloomTap(src, p + 2.0 * d, extent, invSize);
        }
    }
    return total / 32.0;
}

vec3 gfBloomTent9(sampler2D src, vec2 uv, int divisor) {
    vec2 size = vec2(textureSize(src, 0));
    vec2 extent = max(floor(size / float(divisor)), vec2(1.0));
    vec2 p = uv * (size / float(divisor));
    vec3 total = vec3(0.0);
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            float w = float((2 - abs(x)) * (2 - abs(y)));
            total += w * gfBloomTap(src, p + vec2(x, y), extent, 1.0 / size);
        }
    }
    return total / 16.0;
}

#ifndef GF_SURFACE_PCSS_GLSL
#define GF_SURFACE_PCSS_GLSL

// Offset in light-view blocks before applying the radial shadow warp.
ivec2 gfPcssPixel(vec3 raw, vec2 offset)
{
    vec2 xy = raw.xy + mat2(shadowProjection) * offset;
    vec2 uv = 0.5 + 0.5 * distortShadowClipPos(vec3(xy, raw.z)).xy;
    return ivec2(floor(uv * vec2(gfShadowMapSize)));
}

#if GF_SHADOW_BIAS_TYPE == 0
// Independent hardware-comparison sampler. Raw shadowtex1 remains available
// to the blocker search, fog and the other bias/colored-transmission paths.
uniform sampler2DShadow shadowtex1HW;

vec2 gfHwPcssUv(vec3 raw, vec2 offset)
{
    vec2 xy = raw.xy + mat2(shadowProjection) * offset;
    return 0.5 + 0.5 * distortShadowClipPos(vec3(xy, raw.z)).xy;
}

float gfHwReceiverDepth(vec2 texel, vec3 reference, vec4 gradient, bool hardware)
{
    vec2 delta = texel - reference.xy;
    float radial = 1.0 + dot(gradient.zw, delta);
    float d = reference.z + dot(gradient.xy, delta) * radial;
    // A bilinear comparison covers up to one adjacent receiver-plane texel.
    // Limit the extra allowance on very steep surfaces.
    if (hardware) {
        float footprint = dot(abs(gradient.xy), vec2(abs(radial))) +
                          abs(dot(gradient.xy, delta)) * dot(abs(gradient.zw), vec2(1.0));
        d -= min(footprint, 0.125 / max(gfShadowDepthRange(), 1e-6));
    }
    return d;
}

float gfHwPcssTap(vec2 uv, vec3 reference, vec4 gradient)
{
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 1.0;
    vec2 texel = uv * vec2(gfShadowMapSize) - 0.5;
    return textureLod(shadowtex1HW, vec3(uv, gfHwReceiverDepth(texel, reference, gradient, true)), 0.0);
}

// Four raw-depth blocker samples, contact-aware adaptive 2..8 HW PCF taps.
// This follows the efficient two-stage PCSS model with a bounded world-space
// disk. All receiver depths use Grafun's own radial map and existing bias.
vec3 gfOpaqueHwPcss(vec3 raw, vec3 center, ivec2 p, vec3 reference,
                    vec4 gradient, vec3 lightNormal, float firstDepth,
                    vec3 central, bool solar)
{
    float scale = max(far, 1.0);
    float warp = (1.0 - gfShadowWarp) + gfShadowWarp * length(raw.xy) * shadowDistance / scale;
    float pitch = max(2.0 * scale * warp / float(gfShadowMapSize.x), 1e-6);
    if (abs(lightNormal.z) < 0.01) return central;
    const float search = 0.15;
    const float radiusCap = 0.30;
    float angularRadius = 0.02 * (solar ? float(SUN_SIZE) : float(MOON_SIZE)) / 100.0;
    if (search < 0.5 * pitch) return vec3(gfHwPcssTap(center.xy, reference, gradient));

    float angle = 6.2831853 * fract(52.982 * fract(dot(vec2(p), vec2(0.06711, 0.00584))));
    vec2 dir = vec2(cos(angle), sin(angle));
    const mat2 turn = mat2(-0.737369, 0.675490, -0.675490, -0.737369);
    const vec4 searchRing = vec4(0.0, 0.50, 0.70710678, 0.86602540);
    float gapSum = 0.0;
    float count = 0.0;
    float depthRange = gfShadowDepthRange();
    float minGap = max(0.015 / max(depthRange, 1e-6), 2.0 * gfShadowDepthUnit);
    for (int i=0; i<4; ++i) {
        ivec2 tap = i==0 ? p : gfPcssPixel(raw, dir * (search * searchRing[i]));
        dir = turn * dir;
        if (any(lessThan(tap, ivec2(0))) || any(greaterThanEqual(tap, gfShadowMapSize))) continue;
        float z = all(equal(tap,p)) ? firstDepth : texelFetch(shadowtex1,tap,0).r;
        if (z >= 1.0) continue;
        // Remove the receiver plane from blocker depth using the same
        // gradient as filtering. No per-blocker inverse radial warp.
        float biasedDelta = gfHwReceiverDepth(vec2(tap), reference, gradient, false) - reference.z;
        float gap = center.z + biasedDelta - z;
        if (gap > minGap) {
            gapSum += gap;
            count += 1.0;
        }
    }
    if (count == 0.0) return central;
    float radius = clamp(angularRadius * depthRange * gapSum / count,
                         min(2.0*pitch, radiusCap), radiusCap);
    int steps = clamp(int(2.0 + radius / pitch), 2, 8);
    float inverseSteps = 1.0 / float(steps);
    float sum = 0.0;
    for (int i=0; i<steps; ++i) {
        float r = radius * sqrt((float(i) + 0.5) * inverseSteps);
        sum += gfHwPcssTap(gfHwPcssUv(raw, dir * r), reference, gradient);
        dir = turn * dir;
    }
    float visibility = sum * inverseSteps;
    return vec3(visibility * visibility * (3.0 - 2.0 * visibility));
}
#endif

vec3 gfSurfacePcss(vec4 clip, GfShadowReceiver receiver, bool solar)
{
    if (!receiver.surface) return gfReceiverShadow(clip, receiver);
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 raw = clip.xyz / clip.w;
    vec3 center = distortShadowClipPos(raw) * 0.5 + 0.5;
    if (!gfShadowCoordInside(center)) return vec3(1.0);
    const ivec2 size = gfShadowMapSize;
    ivec2 p = min(ivec2(center.xy * vec2(size)), size - 1);
    vec3 n = mat3(shadowModelView) * receiver.normal;
    vec4 gradient = vec4(0.0);
#if GF_SHADOW_BIAS_TYPE == 0
    vec3 reference = vec3(center.xy * vec2(size) - 0.5, center.z);
    gradient = gfStandardGradient(raw.xy, receiver, size, reference.z);
#else
    vec3 reference = raw;
    receiver = gfReceiverInFrame(receiver, mat3(shadowModelView));
#endif
    // The center is both a visibility tap and the first blocker candidate.
    bool frontLayer = gfShadowNeedsFrontLayer();
    float firstDepth = frontLayer ? texelFetch(shadowtex0,p,0).r : texelFetch(shadowtex1,p,0).r;
    vec3 central = gfShadowTapKnown(p, size, reference, receiver, gradient, frontLayer, firstDepth);
#if GF_SHADOW_BIAS_TYPE == 0
    if (!frontLayer) return gfOpaqueHwPcss(raw, center, p, reference, gradient, n, firstDepth, central, solar);
#endif
    // Orthographic directional light: penumbra = blocker separation * tan(angular radius).
    float disc = solar ? float(SUN_SIZE) : float(MOON_SIZE);
    float slope = tan(radians(0.0025 * disc));
    float search = min(1.5, 64.0 * slope);
    float scale = max(far, 1.0);
    float warp = (1.0 - gfShadowWarp) + gfShadowWarp * length(raw.xy) * shadowDistance / scale;
    float pitch = 2.0 * scale * warp / float(size.x);
    if (search < 0.5 * pitch || abs(n.z) < 0.01) return central;

    // Stable pattern in shadow texel space. Reject the receiver plane on slopes.
    float angle = 6.2831853 * fract(52.982 * fract(dot(vec2(p), vec2(0.06711, 0.00584))));
    vec2 dir = vec2(cos(angle), sin(angle));
    const mat2 turn = mat2(-0.737369, 0.675490, -0.675490, -0.737369);
    float separation = 0.0;
    float count = 0.0;
    for (int i = 0; i < 5; ++i) {
        ivec2 tap = i == 0 ? p : gfPcssPixel(raw, dir * (search * float(i) * 0.25));
        dir = turn * dir;
        if (any(lessThan(tap, ivec2(0))) || any(greaterThanEqual(tap, size))) continue;
        bool sameCenter = all(equal(tap,p));
        float z = !frontLayer && sameCenter ? firstDepth : texelFetch(shadowtex1, tap, 0).r;
        if (frontLayer) {
            float front = sameCenter ? firstDepth : texelFetch(shadowtex0, tap, 0).r;
            if (front < z && texelFetch(shadowcolor0, tap, 0).a <= 0.75) z = front;
        }
        if (z >= 1.0) continue;
        vec2 xy;
        if (!gfShadowTexelXY(tap, size, xy)) continue;
        vec2 delta = mat2(shadowProjectionInverse) * (xy - raw.xy);
        float gap = (center.z - z) * gfShadowDepthRange() + dot(n.xy, delta) / n.z;
        if (gap > max(0.015, 2.0 * gfShadowDepthUnit * gfShadowDepthRange())) {
            separation += gap;
            count += 1.0;
        }
    }
    if (count == 0.0) return central;
    float radius = min(search, slope * separation / count);
    if (radius <= pitch * 0.25) return central;
    vec3 sum = central;
    for (int i = 0; i < 8; ++i) {
        float r = radius * sqrt((float(i) + 0.5) * 0.125);
        ivec2 tap = gfPcssPixel(raw, dir * r);
        dir = turn * dir;
        // Keep every weight and the original addition order, even for duplicates.
        sum += all(equal(tap,p)) ? central : gfShadowTap(tap, size, reference, receiver, gradient);
    }
    return mix(central, sum / 9.0, smoothstep(0.25, 1.0, radius / pitch));
}
#endif

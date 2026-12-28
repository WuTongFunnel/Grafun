// Water stores XZ slope in RG and compressed fog caustic gain in B. Shadow receivers decode it as white.
#ifdef GRAFUN_WATER_CASTER
#ifndef GRAFUN_GLOBAL_UNIFORMS_GLSL
uniform float frameTimeCounter;
#endif
#include "/lib/water_waves.glsl"

vec4 gfEncodeWaterShadow(vec2 worldXZ, vec3 flatNormal)
{
    float invLen = inversesqrt(max(dot(flatNormal, flatNormal), 1e-20));
    vec3 n = flatNormal * invLen;
    if (abs(n.y) <= 0.01) {
        // A vertical side is still water for optical depth, but has no
        // height-field waves or caustic gain. RG stores its horizontal normal.
        return vec4((128.0 + 127.0 * n.xz) / 255.0, 128.0 / 255.0, 0.875);
    }
    vec2 baseSlope = -n.xz / n.y;
    bool flatSurface = dot(baseSlope, baseSlope) <= 1e-6;
    vec2 slope;
    vec4 curvature;
    gfBakedSurface(worldXZ, slope, curvature);
    // Flat surfaces keep the previous wave encoding. Sloped surfaces store
    // the compressed geometric slope; the receiver evaluates the same
    // wave gradient at its true entry point, keeping the base slope stable.
    vec2 encodedSlope = flatSurface ? slope : baseSlope / (1.0 + abs(baseSlope));
    float encoded = 1.0;
#if defined(GF_WATER_FOG_CAUSTICS) && GF_FOG_CAUSTIC_MODE == 0
    float lap = curvature.w;
    if (!flatSurface) {
        // Contract the wave Hessian with the inverse metric of the sloped
        // height field. The planar geometric base itself has zero Hessian.
        vec2 Hb = vec2(dot(curvature.xy, baseSlope), dot(curvature.yz, baseSlope));
        lap -= dot(baseSlope, Hb) / (1.0 + dot(baseSlope, baseSlope));
    }
    // First-order focusing at a fixed 4-block reference path. Crests converge.
    float focus = -4.0 * (1.0 - 1.0 / GF_WATER_IOR) * lap;
    float gain = max(0.0, 1.0 + focus);
    // Neutral gain maps exactly to byte 128.
    encoded = (256.0 / 255.0) * gain / (1.0 + gain);
#endif
    return vec4((128.0 + 127.0 * encodedSlope) / 255.0, encoded, flatSurface ? 1.0 : 0.9375);
}
#endif

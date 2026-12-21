// Water stores XZ slope in RG and compressed fog caustic gain in B. Shadow receivers decode it as white.
#ifdef GRAFUN_WATER_CASTER
#ifndef GRAFUN_GLOBAL_UNIFORMS_GLSL
uniform float frameTimeCounter;
#endif
#include "/lib/water_waves.glsl"

vec4 gfEncodeWaterShadow(vec2 worldXZ)
{
    vec2 slope = gfBakedSlope(worldXZ);
    float encoded = 1.0;
#if defined(GF_WATER_FOG_CAUSTICS) && GF_FOG_CAUSTIC_MODE == 0
    float lap = gfBakedCurvature(worldXZ).w;
    // First-order focusing at a fixed 4-block reference path. Crests converge.
    float focus = -4.0 * (1.0 - 1.0 / GF_WATER_IOR) * lap;
    float gain = max(0.0, 1.0 + focus);
    // Neutral gain maps exactly to byte 128.
    encoded = (256.0 / 255.0) * gain / (1.0 + gain);
#endif
    return vec4((128.0 + 127.0 * slope) / 255.0, encoded, 1.0);
}
#endif

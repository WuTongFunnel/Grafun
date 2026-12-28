#ifndef GRAFUN_WATER_SURFACE_GLSL
#define GRAFUN_WATER_SURFACE_GLSL

uniform int isEyeInWater;

#include "/lib/water_fresnel.glsl"

#include "/lib/water_waves.glsl"

#ifdef GF_WATER_HEIGHT_OFFSET
float gfWaterHeight(vec3 pos)
{
    return gfBakedHeight(pos.xz + cameraPosition.xz);
}
#endif

vec3 grafunWaterNormal(vec3 geometricNormal, vec3 cameraRelativePos)
{
    // geometricNormal is unit length at every caller.
    vec3 n = geometricNormal;
    float facing = dot(n, gfLocalUp(cameraRelativePos));
    // A vertical water wall is not a single-valued XZ height field.
    if (abs(facing) <= 0.01) return n;

    vec3 flatPos = spherical_unmapping(cameraRelativePos);
    vec2 pos = flatPos.xz + cameraPosition.xz;
    vec2 gradient = gfBakedSlope(pos);

    // h(x,z) = h_geometry(x,z) + h_wave(x,z). Add those derivatives
    // before normalizing, rather than projecting a unit normal perturbation.
    // For a flat face abs(facing)=1; the signed factor also handles backfaces.
    vec3 slope = gfBendCovector(flatPos, vec3(gradient.x, 0.0, gradient.y));
    return normalize(n - facing * slope);
}

#endif

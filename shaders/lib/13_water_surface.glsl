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
    vec3 n = normalize(geometricNormal);
    float facing = dot(n, gfLocalUp(cameraRelativePos));
    float surfaceWeight = smoothstep(0.35, 0.85, abs(facing));
    if (surfaceWeight <= 0.0) return n;

    vec3 flatPos = spherical_unmapping(cameraRelativePos);
    vec2 pos = flatPos.xz + cameraPosition.xz;
    vec2 gradient = gfBakedSlope(pos);

    // Project the slope onto the surface and flip it for underwater views.
    vec3 slope = gfBendCovector(flatPos, vec3(gradient.x, 0.0, gradient.y));
    slope -= n * dot(n, slope);
    return normalize(n - sign(facing) * surfaceWeight * slope);
}

#endif

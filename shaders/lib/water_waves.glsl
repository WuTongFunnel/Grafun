#ifndef GRAFUN_WATER_WAVES_GLSL
#define GRAFUN_WATER_WAVES_GLSL

#include "/lib/water_decode.glsl"
#ifdef GF_WATER_HEIGHT_OFFSET
uniform sampler2D gfHeightMap;
#endif
uniform sampler2D gfNormalMap;
uniform sampler2D gfCurvatureMap;

// Same periodic world-space tile for geometry, shading, shadows and caustics.
vec2 gfWaveUV(vec2 pos)
{
    const vec2 velocity = normalize(vec2(0.80, 0.66)) * 0.60;
    return fract((pos - velocity * frameTimeCounter) / 25.6);
}

#ifdef GF_WATER_HEIGHT_OFFSET
float gfBakedHeight(vec2 pos)
{
    // Read the baked height without an additional amplitude multiplier.
    return textureLod(gfHeightMap, gfWaveUV(pos), 0.0).r * gfWaterHeightScale + gfWaterHeightBias;
}

#endif

vec2 gfBakedSlope(vec2 pos)
{
    vec2 n = textureLod(gfNormalMap, gfWaveUV(pos), 0.0).rg * gfWaterNormalScale + gfWaterNormalBias;
    return -n * inversesqrt(max(1.0 - dot(n,n), 1e-8));
}

// (Hxx, Hxz, Hzz, broader Laplacian for volumetric focusing)
vec4 gfBakedCurvature(vec2 pos)
{
    return textureLod(gfCurvatureMap, gfWaveUV(pos), 0.0) * gfWaterCurvatureScale + gfWaterCurvatureBias;
}
#endif

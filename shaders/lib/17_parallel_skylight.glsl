#ifndef GRAFUN_PARALLEL_SKYLIGHT_GLSL
#define GRAFUN_PARALLEL_SKYLIGHT_GLSL
#include "/lib/ambient_earth.glsl"

// Cache scratch positions in colortex14. Keep out of the (0..5, 0..2)
// persistent small cache rectangle (sun/moon/exposure/TAA).
#define GF_GENERIC_SAMPLE_X 16
#define GF_GENERIC_SAMPLE_Y 0
#define GF_GENERIC_SAMPLE_COUNT 32


vec3 gfGenericSkyUniformSphereDir(uint i, uint sampleTotal)
{
    float u = (float(i) + 0.5) / float(sampleTotal);
    float v = float(bitfieldReverse(i)) * 2.3283064365386963e-10;
    float y = 1.0 - 2.0 * u;
    float radius = sqrt(max(0.0, 1.0 - y * y));
    float phi = 2.0 * PI * v;
    return vec3(radius * cos(phi), y, radius * sin(phi));
}

vec3 gfEvaluateEnvironmentRadiance(vec3 direction)
{
    vec3 rayOrigin = vec3(0.0);
    vec3 rayDir = normalize(direction);



    float distanceToGround = gfEarthSurfaceDistance(rayOrigin, rayDir);
    vec3 backgroundRadiance = distanceToGround >= 0.0
        ? gfAmbientEarth(normalize(rayDir * distanceToGround - earth_core_position))
        : gfStarRadiance(rayDir);
    return atmosphere(rayOrigin, rayDir, backgroundRadiance, 1.0, 64);
}

#endif

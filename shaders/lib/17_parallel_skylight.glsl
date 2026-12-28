#ifndef GRAFUN_PARALLEL_SKYLIGHT_GLSL
#define GRAFUN_PARALLEL_SKYLIGHT_GLSL
#include "/lib/ambient_earth.glsl"

// Full-sphere mean uses 32 equal-solid-angle directions, sampled AFTER deferred1.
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

// The LUT contains scattering only. Add the attenuated ground or stars
// exactly once. Reverse the ray to evaluate the finite ground segment.
vec3 gfEvaluateEnvironmentRadiance(vec3 dir, bool includeSunDisc)
{

    vec3 origin = vec3(0.0);
    float distanceToGround = gfEarthSurfaceDistance(origin, dir);
    vec3 T;
    vec3 background;
    if (distanceToGround >= 0.0) {
        vec3 n = normalize(dir * distanceToGround - earth_core_position);
        background = gfAmbientEarth(n);
        // Stay above the sphere so rounding cannot select its far-side exit.
        vec3 surface = earth_core_position + n * (MC_r + max(1e-4, MC_r * 2e-7));
        vec3 cameraT = onlyafterT(origin, -dir);
        T = distanceToGround == 0.0 ? vec3(1.0)
            : clamp(onlyafterT(surface, -dir) / max(cameraT, vec3(1e-20)), 0.0, 1.0);
    } else {
        T = onlyafterT(origin, dir);
        background = gfStarRadiance(dir);
        // The solar disc is part of the sky background too. Include it
        // before atmospheric and local-ground-fog transmission so the
        // sky-sampling path attenuates the disc just like the stars.
        if (includeSunDisc && gfInsideSunDisc(dir))
            background += sun_see_color * (float(SUN_DISC_BRIGHTNESS) / 100.0);
    }
    // This function builds the sky irradiance used by scene lighting.
    // Ground fog is a view-ray effect only, so it must not attenuate this
    // radiance. The visible sky (including the solar disc and stars) receives
    // ground fog later via the main-view and reflected-ray transport paths.
    // Ground-hit directions are likewise kept free of local-ground-fog edits.
    return gfSampleSkyViewScattering(dir) + T * background;
}


#endif

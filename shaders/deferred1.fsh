#version 450 compatibility
#define GF_FULL_SKY_RAYS
#include "/lib/function.glsl"
#define GF_PRE_OPAQUE_HIZ
#include "/lib/16_ground_fog.glsl"

// Preserve faint night radiance and camera altitudes beyond FP16 range.
/*
const int colortex13Format = RGBA32F;
*/
/* RENDERTARGETS: 13 */
layout(location = 0) out vec4 atmosphericScattering;
layout(rgba32f) uniform writeonly image2D gfLowAirView;
layout(rgba32f) uniform writeonly image2D gfOceanView;
// Ground fog is baked after the current-frame environment-light cache.
flat in int gfSkyRefresh;
flat in vec4 gfSkyMetadata;
flat in float gfSkyMoonState;
flat in vec3 gfLutUp;
flat in vec3 gfLutForward;
flat in vec3 gfLutRight;
flat in vec2 gfLutAngles;
flat in vec4 gfEarthPoseLow;
flat in vec4 gfEarthCameraXZ;

void gfStoreEarthState(ivec2 xy)
{
    int slot = xy.x - GF_EARTH_STATE_X;
    if (xy.y != 0 || slot < 0 || slot > 12)
        return;
    if      (slot < 4)  atmosphericScattering.a = gfEarthPose[slot];
    else if (slot < 8)  atmosphericScattering.a = gfEarthPoseLow[slot - 4];
    else if (slot < 12) atmosphericScattering.a = gfEarthCameraXZ[slot - 8];
    else                atmosphericScattering.a = GF_EARTH_SIGNATURE;
}

void main()
{

    ivec2 xy = ivec2(gl_FragCoord.xy);

    bool refresh = gfSkyRefresh != 0;
    float sunAngleNow = gfSkyMetadata.x;
    float horizonNow = gfSkyMetadata.y;
    float heightNow = gfSkyMetadata.z;
    float moonStateNow = gfSkyMoonState;

    if (!refresh)
    {
        // Cheap history copy: do NOT discard. Iris normally flips colortex13
        // after this pass, so discarding would reveal stale alternate data.
        atmosphericScattering = texelFetch(colortex13, xy, 0);
        gfStoreEarthState(xy);
        return;
    }

    vec2 lutUV = gfSkyViewTexelToUnit(xy);
    vec3 dir = normalize(gfSkyMappedRay(lutUV, gfLutAngles, gfLutUp, gfLutForward, gfLutRight));

    // Sky rows 50..99 and ocean rows 0..49 share the exact camera ray.
    if (xy.y >= GF_OCEAN_SIZE.y)
    {
        // Closest point in planet radii, then back up to the near hit.
        // Cross products avoid subtracting large distances in orbit.
        vec3 closest = cross(dir, cross(gfLutUp, dir)) * max(gfCameraRadius / MC_r, 1.0);
        float halfChord = sqrt(max(0.0, 1.0 - dot(closest, closest)));
        vec3 n = normalize(closest - dir * halfChord);
        vec3 origin = earth_core_position + n * (MC_r + gfSeaEpsilon());
        vec3 reflected = normalize(reflect(dir, n));
        vec3 oceanLow;
        vec3 scatter = gfOceanScatter(origin, reflected, oceanLow);
        vec3 fogTransmittance, fogScatter;
#ifdef GF_GROUND_FOG_LUT
        gfSkyLocalFogFactors(origin, reflected, scatter, false, false,
                             fogTransmittance, fogScatter);
#else
        gfSkyLocalFogFactors(origin, reflected, scatter, false, true,
                             fogTransmittance, fogScatter);
#endif
        scatter += fogScatter - oceanLow * (1.0 - fogTransmittance);
        imageStore(gfOceanView, xy - ivec2(0, GF_OCEAN_SIZE.y),
                   vec4(scatter, fogTransmittance.r));
    }

    // Above the atmosphere, the scattering-only LUT has independent inner
    // and outer limb rows. Keep dir unchanged for ocean and ground-fog LUTs.
    vec3 scatterDir = dir;
    vec3 lowAir = vec3(0.0);
    vec3 scattering;
    if (gfCameraRadius >= MC_ar) {
        vec2 scatterUV = gfSpaceSkyScatteringBakeUV(xy, lutUV);
        scatterDir = normalize(gfSkyMappedRay(scatterUV, gfLutAngles,
                                              gfLutUp, gfLutForward, gfLutRight));
        vec2 airHit = gfSpaceRaySphere(vec3(0.0), scatterDir, MC_ar);
        vec2 solidHit = gfSpaceRaySphere(vec3(0.0), scatterDir, MC_r);
        float startT = max(airHit.x, 0.0);
        float endT = solidHit.x > 0.0 ? min(airHit.y, solidHit.x) : airHit.y;
        scattering = vec3(0.0);
        if (endT > startT)
            scattering = Atomfog(vec3(0.0), scatterDir * startT, scatterDir * endT, 32, true, lowAir);
    } else {
        scattering = atmosphere(vec3(0.0), dir, vec3(0.0), 1.0, 32, true, lowAir);
    }

#ifdef AIRGLOW
    if (!gfUseDirectAirglow(heightNow))
        scattering += airglow(vec3(0.0), scatterDir);
#endif

    imageStore(gfLowAirView, xy, vec4(lowAir, 1.0));

    float metadata = 1.0;
    if (xy.y == 0)
    {
        if      (xy.x == 0) metadata = GF_SKYVIEW_CACHE_SIGNATURE;
        else if (xy.x == 1) metadata = sunAngleNow;
        else if (xy.x == 2) metadata = horizonNow;
        else if (xy.x == 3) metadata = heightNow;
        else if (xy.x == 4) metadata = moonStateNow;
        else if (xy.x == 5) metadata = gfSkyMetadata.w;
        else if (xy.x == 6) metadata = float(SUN_BRIGHTNESS);
        else if (xy.x == 7) metadata = float(MOONLIGHT_BRIGHTNESS);
        else if (xy.x == GF_SKY_SCENE_SCALE_X) metadata = sunk;
        else if (xy.x == GF_SKY_FOG_REFRESH_FRAME_X) metadata = float(frameCounter);
        else if (xy.x == GF_SKY_FOG_DENSITY_X) metadata = gfGroundFogSolarDensity(cos(sunAngleNow));
#ifdef AIRGLOW
        else if (xy.x == GF_AIRGLOW_CACHE_X) metadata = gfAirglowCacheSetting;
#endif
    }
    atmosphericScattering = vec4(scattering, metadata);
    gfStoreEarthState(xy);

}

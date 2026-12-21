#version 450 compatibility
#include "/lib/function.glsl"

// Preserve faint night radiance and camera altitudes beyond FP16 range.
/*
const int colortex13Format = RGBA32F;
*/
/* RENDERTARGETS: 13 */
layout(location = 0) out vec4 atmosphericScattering;
layout(rgba32f) uniform writeonly image2D gfOceanView;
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
        vec3 scatter = gfOceanScatter(origin, normalize(reflect(dir, n)));
        imageStore(gfOceanView, xy - ivec2(0, GF_OCEAN_SIZE.y), vec4(scatter, 1.0));
    }

    // Sky-View LUT: 32 midpoint samples with quadratic non-uniform spacing.
    vec3 scattering = atmosphere(
        vec3(0.0), dir, vec3(0.0),
        1.0, 32, true
    );

#ifdef AIRGLOW
    float bakedWeight = 1.0 - gfDirectAirglowWeight(heightNow);
    if (bakedWeight > 0.0)
        scattering += bakedWeight * airglow(vec3(0.0), dir);
#endif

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
#ifdef GF_STAR_SCATTERING
        else if (xy.x < 11) metadata = (gfStarRotation * gfLutUp)[xy.x - 8];
        else if (xy.x < 14) metadata = (gfStarRotation * gfLutForward)[xy.x - 11];
#endif
    }
    atmosphericScattering = vec4(scattering, metadata);
    gfStoreEarthState(xy);

}

#include "/lib/setting.glsl"
// Scene compositing only performs volumetric/water beam shadow lookups; it has no
// surface receiver for CPDB/RPDB. Keep this pass on the standard point-depth
// path so the large caster/receiver-plane solver is not compiled here.
#if GF_SHADOW_BIAS_TYPE != 0
#undef GF_SHADOW_BIAS_TYPE
#define GF_SHADOW_BIAS_TYPE 0
#endif
#define GF_READ_OCEAN_VIEW
#define GF_READ_GROUND_FOG_VIEW
#define GF_VIEW_BASIS_INPUT 1
flat in vec3 gfViewUp, gfViewForward, gfViewRight;
#define GF_FULLSCREEN_JITTER 1
#include "/lib/function.glsl"
#include "/lib/12_cloud.glsl"
#include "/lib/scene_positions.glsl"
#include "/lib/scene_layers.glsl"
#include "/lib/16_ground_fog.glsl"

in vec2 texcoord;

#if defined(GF_HIZ_SSR) && defined(GRAFUN_REFLECTIONS)
#include "/lib/ssr_demand.glsl"
layout(r32ui) coherent uniform uimage2D gfReflectionDemand;
#endif

// Combine both lighting layers before applying view-path fog.
vec3 gfComposeTranslucentBeforeFog(vec4 materialFlags, vec4 color, ivec2 pixel,
                                    bool backSky, out vec3 alphaColor)
{
    alphaColor = vec3(1.0);
    if (materialFlags.b > 0.5 || gfIsIceMaterial(materialFlags))
        return color.rgb;

    if (materialFlags.g > 0.5)
    {
        vec3 reflection = gfHdrFetch(colortex12, pixel, 0).rgb;
        return 0.5 * reflection + 0.48 * color.rgb;
    }
    if (backSky) return color.rgb;

    vec3 tint = texelFetch(colortex3, pixel, 0).rgb;
    if (materialFlags.r == 0.0 && all(equal(tint, vec3(1.0)))) return color.rgb;
    alphaColor = pow(tint, vec3(2.2));
    if (materialFlags.r == 0.0) return alphaColor * color.rgb;
    vec3 reflection = gfHdrFetch(colortex12, pixel, 0).rgb;
    return alphaColor * color.rgb + reflection * materialFlags.r;
}


vec3 gfSkyAirSegment(vec3 origin, vec3 target, vec3 color, float depth, int steps, vec3 fogT)
{
    vec3 direction = normalize(target - origin);
    vec3 airOrigin = gfAirSamplePosition(origin);
    target += airOrigin - origin;
    origin = airOrigin;
    vec3 skyColor;
#ifdef SKY_VIEW_LUT
    vec3 scattering = gfSampleSkyViewScatteringClass(direction, -1, vec3(1.0));
    vec3 transmittance = onlyafterT(origin, direction);
    skyColor = scattering + color * transmittance;
#else
    vec3 lowAir;
    skyColor = atmosphere(origin, target, color, depth, steps, false, lowAir);
#ifdef AIRGLOW
    skyColor += airglow(origin, direction);
#endif
#endif
    skyColor = gfCloudSky(origin, direction, skyColor, false) * fogT;
    return skyColor;
}

vec3 gfSkyAirSegment(vec3 origin, vec3 target, vec3 color, float depth, int steps)
{
    return gfSkyAirSegment(origin, target, color, depth, steps, vec3(1.0));
}

// The three programs write disjoint pixels into the same back buffer.
// Sky owns every front-sky pixel, including underwater misses.
bool gfNeedsTransparentPass(GfSceneLayers layers, vec4 flags, int medium)
{
#if GF_WATER_RENDER_TYPE == 0
    if (medium == 1 || (medium == 0 && layers.rear >= 1.0 && flags.b > 0.5))
        return true;
#endif
    return layers.translucent;
}

float gfOpaqueSkyLight(ivec2 pixel)
{
#if GF_GROUND_FOG_ENABLED != 0
    float light = texelFetch(colortex1, pixel, 0).g;
    return light * light;
#else
    return 0.0;
#endif
}

void gfMarkReflection(vec4 materialFlags)
{
#if defined(GF_HIZ_SSR) && defined(GRAFUN_REFLECTIONS)
    // Reuse the exact per-pixel material and front-sky decisions already
    // needed for this pass. Mark before any underwater/fog early returns.
    if (gfReflectionMaterialEligible(materialFlags, wetness) &&
        gfMaterialUsesSSR(materialFlags)) {
        // Avoid serializing every reflective pixel on one global atomic.
        // Races before the first write are harmless: the only update is OR 1.
        if (imageLoad(gfReflectionDemand, ivec2(0)).r == 0u)
            imageAtomicOr(gfReflectionDemand, ivec2(0), 1u);
    }
#endif
}

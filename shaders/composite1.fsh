#version 450 compatibility
// Background initial values replace the redundant vanilla sky draws.
const bool colortex0Clear = true;
const bool colortex9Clear = true;
const vec4 colortex9ClearColor = vec4(1.0, 0.0, 0.0, 1.0);
const vec4 colortex0ClearColor = vec4(0.0, 0.0, 0.0, 1.0);
const bool colortex1Clear = false;
const bool colortex2Clear = false;
const bool colortex3Clear = true;
const vec4 colortex3ClearColor = vec4(1.0, 1.0, 1.0, 0.0);
const bool colortex4Clear = false;
const bool colortex5Clear = false;
// Both lighting layers read the original G-buffer before the MRT flip.
#define PI 3.1415926535
#define GF_FULLSCREEN_JITTER 1
#define GF_SURFACE_PRESENCE_INPUT
#include "/lib/function.glsl"
#include "/lib/scene_layers.glsl"
#include "/lib/surface_lighting_cache.glsl"
#include "/lib/far_surface_shadow.glsl"
#include "/lib/plant_sky.glsl"
#ifdef GF_CLOUDS
#ifdef GF_CLOUD_GROUND_SHADOWS
#include "/lib/cloud_field.glsl"

float gfCloudGroundShadow(vec3 p, vec3 dir) {
    if (GF_CLOUD_COVER <= 0.0 ||
        dot(p - earth_core_position, dir) <= 0.0) return 1.0;
    // Sample only the cloud shell, skipping the clear air below its base.
    float a = max(0.0, gfCloudRoots(p, dir, gfCloudLow).y);
    float b = gfCloudRoots(p, dir, gfCloudHigh).y;
    if (b <= a) return 1.0;
    float ds = (b - a) / float(GF_CLOUD_LIGHT_STEPS);
    float tau = 0.0;
    for (int i = 0; i < GF_CLOUD_LIGHT_STEPS; ++i) {
        vec3 q = p + dir * (a + (float(i) + 0.5) * ds);
        tau += gfCloudField(q, gfCloudHeight(q), false) * ds * earth_factor;
    }
    return exp(-tau);
}
#endif
#endif
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_sunlight.glsl"
#else
// The legacy water path has no water_sunlight include, but still uses the
// active shadow caster for solar/lunar lighting.
vec3 gfWaterActiveLightDirection()
{
    return normalize(mat3(gbufferModelViewInverse) * normalize(shadowLightPosition));
}
bool gfWaterActiveLightIsSun()
{
    return dot(gfWaterActiveLightDirection(), sun_world) > 0.0;
}
#endif
#ifdef GF_VOXEL_RT
#include "/lib/voxel_trace.glsl"
#include "/lib/voxel_diffuse.glsl"
#endif
uniform int renderStage;
in vec2 texcoord;

uniform float nightVision;
/*
const int colortex1Format = RG8;
*/
/*
const int colortex0Format = RGB16F;
*/
/*
const int colortex9Format = R16F;
*/
/*
const int colortex5Format = RGBA16F;
*/
/*
const int colortex4Format = RGBA16F;
*/
/*
const int colortex7Format = R16F;
*/
#ifdef TAA
/*
const int colortex6Format = RGBA32F;
*/
const bool colortex6Clear = true;
const vec4 colortex6ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
#else
const bool colortex6Clear = false;
#endif
/*
const int colortex2Format = RGBA16F;
*/
/*
const int colortex15Format = RGBA16F;
*/
#if !defined(GF_FAR_SCREEN_SHADOWS) && defined(GF_HIZ_SSR) && defined(GF_WATER_REFRACTION) && GF_REFRACTION_TYPE == 0
layout(r32ui) coherent uniform uimage2D gfRefractionDemand;
#endif
/*
const int colortex12Format = RGBA16F;
*/
/* RENDERTARGETS: 0,15,12,4 */
layout(location = 0) out vec4 rearLight;
layout(location = 1) out vec4 rearPosition;
layout(location = 2) out vec4 frontLight;
layout(location = 3) out vec4 frontPosition;

void gfLightRear(ivec2 pixel, GfSceneLayers layers, out vec4 color, out vec4 worldpos) {

  	color = vec4(texelFetch(colortex0, pixel, 0).rgb, texelFetch(colortex9, pixel, 0).r);

#ifndef GF_VOXEL_RT
    float ao = color.a * color.a;
#endif
	color.rgb = pow(color.rgb, vec3(2.2));

    float depth = layers.rear;
    bool opaqueSky = depth >= 1.0;
#ifdef DISTANT_HORIZONS
    bool dhOpaque = layers.dhRear;
#endif
    vec2 dtexcoord = texcoord;
#ifdef TAA
    if (!opaqueSky) dtexcoord -= 0.5 * djlitter;
#endif
vec4 NDC_Pos   = vec4(dtexcoord, depth, 1.0) * 2.0 - 1.0;
    vec4 viewPos = gbufferProjectionInverse * NDC_Pos;
#ifdef DISTANT_HORIZONS
    if (dhOpaque) viewPos = dhProjectionInverse * NDC_Pos;
#endif
    viewPos /= viewPos.w;
    vec3 temp_pixel_world_pos = (gbufferModelViewInverse * viewPos).xyz;
    worldpos = vec4(temp_pixel_world_pos, opaqueSky ? 0.0 : min(-viewPos.z, 65504.0));

    // composite4 adds the sky. Preserve any non-black background contribution.
    if (opaqueSky && all(equal(color.rgb, vec3(0.0)))) return;
  	vec2 light=texelFetch(colortex1, pixel, 0).rg;
	vec4 encodedNormalData = texelFetch(colortex2, pixel, 0);
    vec3 encodedNormal = encodedNormalData.rgb;
    bool uniformPlantSun = !opaqueSky && (encodedNormalData.a == 2.0 || encodedNormalData.a == 3.0);
    float plantScatter = uniformPlantSun ? gfPlantScatterFactor : 0.0;
    vec3 normal = normalize((encodedNormal - 0.5) * 2.0);
// Direct solar and lunar lighting, without sky irradiance.
#ifdef Realtime_Sunlight
vec3 sunlightColor = light_color * onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), sun_world);
vec3 moonlightcolor = moon_color* onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), -sun_world);
#else
vec3 sunlightColor = gfCachedSolar;
vec3 moonlightcolor = gfCachedLunar;
#endif
//shadow
vec3 shadow=vec3(1);
vec3 localUp = gfLocalUp(temp_pixel_world_pos);
bool waterLightIsSun = gfWaterActiveLightIsSun();
float activeCos, lunarCos;
vec3 sunWaterT = vec3(1.0), receiverLight = gfWaterActiveLightDirection();
{
    vec4 shadowClipPos = shadowProjection * (shadowModelView * vec4(temp_pixel_world_pos, 1.0));
    float invProjW = gbufferProjectionInverse[2][3];
#ifdef DISTANT_HORIZONS
    if (dhOpaque) invProjW = dhProjectionInverse[2][3];
#endif
    GfShadowReceiver receiver = gfScreenReceiver(viewPos.xyz, invProjW, normal);
#if GF_WATER_RENDER_TYPE == 0
    // Sky pixels cannot receive surface-water attenuation; the sky/fog path handles that.
    if (!opaqueSky) sunWaterT = gfWaterSunlight(shadowClipPos, temp_pixel_world_pos, localUp, receiver, viewPos.z, receiverLight
#ifdef DISTANT_HORIZONS
        , dhOpaque
#endif
    );
#endif
    // Refraction may have changed both the normal incidence and the shadow ray.
    float directCos = dot(receiverLight, normal);
    // Grass uses local horizontal incidence, leaves use uniform diffuse fill.
    // Keep the original normal-dependent model for non-plants and moonlight.
    activeCos = (uniformPlantSun && waterLightIsSun)
        ? gfPlantDirectSun(encodedNormalData.a, receiverLight, localUp)
        : clamp(directCos, 0.0, 1.0);
    lunarCos = waterLightIsSun ? clamp(dot(-sun_world, normal), 0.0, 1.0) : activeCos;
    bool needsShadow = (waterLightIsSun && (activeCos > 0.0 || plantScatter > 0.0) && any(notEqual(sunlightColor, vec3(0.0))))
                    || (lunarCos > 0.0 && any(notEqual(moonlightcolor, vec3(0.0))));
    if (needsShadow && !opaqueSky) {
        shadow = gfSurfaceVisibility(viewPos.xyz, temp_pixel_world_pos.xz, shadowClipPos, receiver, waterLightIsSun);
    }
}
#ifdef GF_CLOUDS
#ifdef GF_CLOUD_GROUND_SHADOWS
// Project from this receiver independently of terrain shadow-map coverage.
if (!opaqueSky) shadow *= gfCloudGroundShadow(temp_pixel_world_pos, waterLightIsSun ? sun_world : -sun_world);
#endif
#endif

//light

float reallight=light.r*light.r;
reallight=smoothstep(0,1,reallight)*reallight;
	vec3 blocklight =reallight * blocklightColor;
	vec3 sun_sign=shadow;

if (sun_theta_c < 0.0 || dot(localUp, sun_world) < 0.0)
    sun_sign *= sunCanReachPoint(gfAirSamplePosition(temp_pixel_world_pos), waterLightIsSun ? sun_world : -sun_world);
vec3 sunlight = waterLightIsSun
    ? sun_sign * sunlightColor * activeCos
    : vec3(0.0);
vec3 moonlight = moonlightcolor * lunarCos * shadow;
if (waterLightIsSun) sunlight *= sunWaterT;
else moonlight *= sunWaterT;
vec3 plantScatteredLight = vec3(0.0);
if (plantScatter > 0.0) {
    // Solar scattering has a directional response and respects real shadows.
    float solarScatterWeight = gfPlantSolarScatterWeight(dot(receiverLight, normal));
    vec3 solarIncident = waterLightIsSun
        ? sun_sign * sunlightColor * sunWaterT * solarScatterWeight
        : vec3(0.0);
    // Ambient scattering is the integral over all directions, independent of N.
    float skyVisibility = light.g * light.g * color.a * color.a;
    vec3 skyIncident = gfPlantFullSphereIncident(gfCachedGlobalSkyMean) * skyVisibility;
    plantScatteredLight = (solarIncident + skyIncident) * plantScatter;
}

vec3 E_light=gfHandLight;
float handDistanceSquared=dot(temp_pixel_world_pos,temp_pixel_world_pos);
float handInvDistance=inversesqrt(max(handDistanceSquared,1e-20));
vec3 right_hand_light=(E_light*handInvDistance*handInvDistance)
    *clamp(dot(-temp_pixel_world_pos*handInvDistance,normal),0,1);
#ifdef GF_VOXEL_RT
    bool traceLocal = true;
#ifdef DISTANT_HORIZONS
    traceLocal = !dhOpaque;
#endif
#ifdef TAA
    traceLocal = traceLocal && texelFetch(colortex6, pixel, 0).a != 2.0;
#endif
    vec3 indirect = vec3(0.0);
    if (!opaqueSky) indirect = gfVoxelDiffuse(temp_pixel_world_pos, normal, traceLocal);
    vec3 finallight = blocklight + sunlight + moonlight + right_hand_light + indirect;
#else
vec3 skylightColor = vec3(0.0);
if (uniformPlantSun) {
    skylightColor = gfCachedSky(normal);
} else {
#ifdef Realtime_Skylight
uint t = uint(SKYLIGHT_LIVE_SAMPLES);
for (uint i = 0u; i < t; ++i)
{
    vec3 skyDir = HammersleyCosHemisphereDir(i, t, normal);
    if (skyDir.y < 0.0) continue;
    skylightColor += gfSampleSkyViewScattering(skyDir)
                   + gfTransmittedStars(vec3(0.0), skyDir);
}
skylightColor *= PI / float(t);
#else
skylightColor = gfCachedSky(normal);
#endif
}
float realsky=light.g*light.g;
	vec3 skylight=(skylightColor)*realsky;
    vec3 finallight = blocklight + sunlight + moonlight + right_hand_light + skylight * ao;
#endif
color.rgb *= (finallight / PI + plantScatteredLight);


}

void gfLightFront(ivec2 pixel, GfSceneLayers layers, out vec4 color, out vec4 worldpos) {
    worldpos = vec4(0.0);
    color = texelFetch(colortex3, pixel, 0);
    // Untinted opaque terrain and sky store exactly white transmission.
    if (!layers.translucent && all(equal(color.rgb, vec3(1.0)))) return;
    float depth = layers.front;
    if (!layers.translucent || depth >= 1.0) {
        color.rgb = pow(color.rgb, vec3(2.2));
        return;
    }
#ifdef DISTANT_HORIZONS
    bool dhFront = layers.dhFront;
#endif
    vec2 ndcXY = texcoord * 2.0 - 1.0;
#ifdef TAA
    ndcXY -= djlitter;
#endif
    vec4 ndc = vec4(ndcXY, depth * 2.0 - 1.0, 1.0);
    vec4 viewPos = gbufferProjectionInverse * ndc;
#ifdef DISTANT_HORIZONS
    if (dhFront) viewPos = dhProjectionInverse * ndc;
#endif
    viewPos /= viewPos.w;
    vec3 temp_pixel_world_pos = (gbufferModelViewInverse * viewPos).xyz;
    worldpos = vec4(temp_pixel_world_pos, min(-viewPos.z, 65504.0));
    vec4 materialFlags = texelFetch(colortex8, pixel, 0);
    bool water = materialFlags.b > 0.5;
    if (gfIsIceMaterial(materialFlags)) {
        // No diffuse contribution; retain front position.
        color = vec4(0.0);
        return;
    }
#if !defined(GF_FAR_SCREEN_SHADOWS) && defined(GF_HIZ_SSR) && defined(GF_WATER_REFRACTION) && GF_REFRACTION_TYPE == 0
    if (water &&
        imageLoad(gfRefractionDemand, ivec2(0)).r == 0u)
        imageAtomicOr(gfRefractionDemand, ivec2(0), 1u);
#endif
    if (color.a < 0.1) {
        color.rgb = pow(color.rgb, vec3(2.2));
        return;
    }
#ifndef GF_VOXEL_RT
    float ao = color.a * color.a;
#endif
    if (water) {
#if GF_WATER_RENDER_TYPE == 0
        // Clear dielectric. Preserve position for subsequent optical passes.
        color = vec4(0.0);
        return;
#else
        // colortex3.a counts translucent layers. Glass behind a textured
        // surface must not multiply its diffuse skylight by that count squared.
#ifndef GF_VOXEL_RT
        ao = 1.0;
#endif
#endif
    }
    color.rgb = pow(color.rgb, vec3(2.2));
	vec2 light=texelFetch(colortex4, pixel, 0).rg;
	vec4 encodedNormalData = texelFetch(colortex5, pixel, 0);
	vec3 encodedNormal = encodedNormalData.rgb;
    vec3 normal = normalize((encodedNormal - 0.5) * 2.0);
// Direct solar and lunar lighting, without sky irradiance.
#ifdef Realtime_Sunlight
vec3 sunlightColor = light_color * onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), sun_world);
vec3 moonlightcolor = moon_color* onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), -sun_world);
#else
vec3 sunlightColor = gfCachedSolar;
vec3 moonlightcolor = gfCachedLunar;
#endif
//shadow
vec3 shadow=vec3(0);
vec3 localUp = gfLocalUp(temp_pixel_world_pos);
bool waterLightIsSun = gfWaterActiveLightIsSun();
float activeCos, lunarCos;
vec3 sunWaterT = vec3(1.0), receiverLight = gfWaterActiveLightDirection();
{
    vec4 shadowClipPos = shadowProjection * (shadowModelView * vec4(temp_pixel_world_pos, 1.0));
    float invProjW = gbufferProjectionInverse[2][3];
#ifdef DISTANT_HORIZONS
    if (dhFront) invProjW = dhProjectionInverse[2][3];
#endif
    GfShadowReceiver receiver = gfScreenReceiver(viewPos.xyz, invProjW, normal);
#if GF_WATER_RENDER_TYPE == 0
    sunWaterT = gfWaterSunlight(shadowClipPos, temp_pixel_world_pos, localUp, receiver, viewPos.z, receiverLight
#ifdef DISTANT_HORIZONS
        , dhFront
#endif
    );
#endif
    // Refraction may have changed both the normal incidence and the shadow ray.
    activeCos = clamp(dot(receiverLight, normal), 0.0, 1.0);
    lunarCos = waterLightIsSun ? clamp(dot(-sun_world, normal), 0.0, 1.0) : activeCos;
    bool needsShadow = (waterLightIsSun && activeCos > 0.0 && any(notEqual(sunlightColor, vec3(0.0))))
                    || (lunarCos > 0.0 && any(notEqual(moonlightcolor, vec3(0.0))));
    needsShadow = needsShadow || encodedNormalData.a > 1.0;
    if (needsShadow) {
        shadow = gfSurfaceVisibility(viewPos.xyz, temp_pixel_world_pos.xz, shadowClipPos, receiver, waterLightIsSun);
    }
}
#ifdef GF_CLOUDS
#ifdef GF_CLOUD_GROUND_SHADOWS
// Project from this receiver independently of terrain shadow-map coverage.
shadow *= gfCloudGroundShadow(temp_pixel_world_pos, waterLightIsSun ? sun_world : -sun_world);
#endif
#endif
//light
float reallight=light.r*light.r;
reallight=smoothstep(0,1,reallight)*reallight;
	vec3 blocklight =reallight * blocklightColor;
	float sun_sign=1;

if (sun_theta_c < 0.0 || dot(localUp, sun_world) < 0.0)
    sun_sign = sunCanReachPoint(gfAirSamplePosition(temp_pixel_world_pos), waterLightIsSun ? sun_world : -sun_world);
vec3 sunlight = waterLightIsSun
    ? sun_sign * sunlightColor * activeCos * shadow
    : vec3(0.0);
vec3 moonlight = moonlightcolor * lunarCos * shadow;
if (encodedNormalData.a > 1)
{
    sunlight = waterLightIsSun ? sun_sign * sunlightColor * shadow : vec3(0.0);
    moonlight = moonlightcolor * shadow;
}
if (waterLightIsSun) sunlight *= sunWaterT;
else moonlight *= sunWaterT;
vec3 E_light=gfHandLight;
float handDistanceSquared=dot(temp_pixel_world_pos,temp_pixel_world_pos);
float handInvDistance=inversesqrt(max(handDistanceSquared,1e-20));
vec3 right_hand_light=(E_light*handInvDistance*handInvDistance)
    *clamp(dot(-temp_pixel_world_pos*handInvDistance,normal),0,1);
#ifdef GF_VOXEL_RT
    bool traceLocal = true;
#ifdef DISTANT_HORIZONS
    traceLocal = !dhFront;
#endif
    vec3 indirect = gfVoxelDiffuse(temp_pixel_world_pos, normal, traceLocal);
    vec3 finallight = blocklight + sunlight + moonlight + right_hand_light + indirect;
#else
vec3 skylightColor = vec3(0.0);
#ifdef Realtime_Skylight
uint t = uint(SKYLIGHT_LIVE_SAMPLES);
for (uint i = 0u; i < t; ++i)
{
    vec3 skyDir = HammersleyCosHemisphereDir(i, t, normal);
    if (skyDir.y < 0.0) continue;
    skylightColor += gfSampleSkyViewScattering(skyDir)
                   + gfTransmittedStars(vec3(0.0), skyDir);
}
skylightColor *= PI / float(t);
#else
skylightColor = gfCachedSky(normal);
#endif
float realsky=light.g*light.g;
	vec3 skylight=(skylightColor)*realsky;
    vec3 finallight = blocklight + sunlight + moonlight + right_hand_light + skylight * ao;
#endif
color.rgb *=(finallight/PI);

}

void main()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    GfSceneLayers layers = gfSceneLayers(pixel, texcoord);
    gfLightRear(pixel, layers, rearLight, rearPosition);
    gfLightFront(pixel, layers, frontLight, frontPosition);
    rearLight.rgb = gfSceneHdrEncode(rearLight.rgb);
    frontLight.rgb = gfHdrEncode(frontLight.rgb);
}

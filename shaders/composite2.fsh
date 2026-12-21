
  //透明物体延迟渲染
#version 450 compatibility
#include "/lib/function.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_sunlight.glsl"
#endif
#ifdef GF_VOXEL_RT
#include "/lib/voxel_trace.glsl"
#include "/lib/voxel_diffuse.glsl"
#endif
uniform int renderStage;
uniform float nightVision;
in vec2 texcoord;
/*
const int colortex9Format = RGBA16F;
*/
/*
const int colortex0Format = RGBA32F;
*/
/*
const int colortex4Format = RGBA16F;
*/
/* RENDERTARGETS: 9,4 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 worldpos;
void main() {
  	color = texture(colortex3, texcoord);
#ifndef GF_VOXEL_RT
    float ao=color.a*color.a;
#endif
    // Read the original light map on the input side of Iris's buffer flip.
    // Output 4 now holds only visible translucent surfaces, including clear water.
    worldpos = vec4(0.0);
    color.rgb = pow(color.rgb, vec3(2.2));
    float depth = textureLod(depthtex0, texcoord, 0.0).r;
#ifdef DISTANT_HORIZONS
    if (!gfDhHasTranslucent(texcoord)) return;
    bool dhFront = gfDhFrontAt(texcoord);
    if (dhFront) depth = textureLod(dhDepthTex0, texcoord, 0.0).r;
#else
    if (depth == textureLod(depthtex1, texcoord, 0.0).r) return;
#endif
    if (depth >= 1.0) return;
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
    if (color.a < 0.1) return;
    if (texture(colortex8, texcoord).b > 0.5) {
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
	vec2 light=texture(colortex4, texcoord).rg;
	vec4 encodedNormalData = texture(colortex5, texcoord);
	vec3 encodedNormal = encodedNormalData.rgb;
    vec3 normal = normalize((encodedNormal - 0.5) * 2.0);
// Direct solar and lunar lighting, without sky irradiance.
#ifdef Realtime_Sunlight
vec3 sunlightColor = light_color * onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), sun_world);
vec3 moonlightcolor = moon_color* onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), -sun_world);;
#else
vec3 sunlightColor = texelFetch(colortex14, ivec2(3,1), 0).rgb;
vec3 moonlightcolor = texelFetch(colortex14, ivec2(3,2), 0).rgb;
#endif
//shadow
vec3 shadow=vec3(0);
vec3 localUp = gfLocalUp(temp_pixel_world_pos);
vec3 sunWaterT = vec3(1.0), receiverLight = sun_world;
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
#ifdef DISTANT_HORIZONS
    if (dhFront)
        shadow = gfDhReceiveShadow(shadowClipPos, temp_pixel_world_pos, receiver);
    else
#endif
        shadow = gfReceiverShadow(shadowClipPos, receiver, true);
}
//light
float reallight=pow(light.r,2);
reallight=smoothstep(0,1,reallight)*reallight;
	vec3 blocklight =reallight * blocklightColor;
	float sun_sign=1;
	bool waterLightIsSun = gfWaterActiveLightIsSun();
if (sun_theta_c < 0.0 || dot(localUp, sun_world) < 0.0)
    sun_sign = sunCanReachPoint(gfAirSamplePosition(temp_pixel_world_pos), waterLightIsSun ? sun_world : -sun_world);
vec3 sunlight = waterLightIsSun
    ? sun_sign * sunlightColor * clamp(dot(receiverLight, normal), 0.0, 1.0) * shadow
    : vec3(0.0);
vec3 moonlight = waterLightIsSun
    ? moonlightcolor * clamp(dot(-sun_world, normal), 0.0, 1.0) * shadow
    : moonlightcolor * clamp(dot(receiverLight, normal), 0.0, 1.0) * shadow;
if (encodedNormalData.a > 1)
{
    sunlight = waterLightIsSun ? sun_sign * sunlightColor * shadow : vec3(0.0);
    moonlight = waterLightIsSun ? moonlightcolor * shadow : moonlightcolor * shadow;
}
if (waterLightIsSun) sunlight *= sunWaterT;
else moonlight *= sunWaterT;
vec3 E_light=gfHandLight;
vec3 q=vec3(0,0,0);
vec3 right_hand_light=(E_light/dot(temp_pixel_world_pos-q, temp_pixel_world_pos-q))*clamp(dot(-normalize(temp_pixel_world_pos-q),normal),0,1);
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
    skylightColor += subAtomfog(vec3(0.0), vec3(0.0), skyDir, 1.0)
                   + gfTransmittedStars(vec3(0.0), skyDir);
}
skylightColor *= PI / float(t);
#else
vec3 Lx = normal.x > 0.0 ? texelFetch(colortex14, ivec2(1,0),0).rgb : texelFetch(colortex14, ivec2(1,1),0).rgb;
vec3 Ly = normal.y > 0.0 ? texelFetch(colortex14, ivec2(0,0),0).rgb : texelFetch(colortex14, ivec2(0,1),0).rgb;
vec3 Lz = normal.z > 0.0 ? texelFetch(colortex14, ivec2(2,0),0).rgb : texelFetch(colortex14, ivec2(2,1),0).rgb;
vec3 weights = normal * normal;
skylightColor = weights.x * Lx + weights.y * Ly + weights.z * Lz;
#endif
float realsky=pow(light.g,2);
	vec3 skylight=(skylightColor)*realsky;
    vec3 finallight = blocklight + sunlight + moonlight + right_hand_light + skylight * ao;
#endif
color.rgb *=(finallight/PI);

}

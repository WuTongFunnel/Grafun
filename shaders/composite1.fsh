#version 450 compatibility
const bool colortex1Clear = false;
  //不透明物体延迟渲染
#define PI 3.1415926535
#include "/lib/function.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_sunlight.glsl"
#endif
#ifdef GF_VOXEL_RT
#include "/lib/voxel_trace.glsl"
#include "/lib/voxel_diffuse.glsl"
#endif
uniform int renderStage;
in vec2 texcoord;

uniform float nightVision;
/*
const int colortex0Format = RGBA32F;
*/
/*
const int colortex5Format = RGBA16F;
*/
/*
const int colortex4Format = RGBA16F;
*/
/*
const int colortex7Format = RGBA16F;
*/
#ifdef TAA
/*
const int colortex6Format = RGBA32F;
*/
const bool colortex6Clear = true;
#else
const bool colortex6Clear = false;
#endif
/*
const int colortex2Format = RGBA16F;
*/
/*
const int colortex15Format = RGBA16F;
*/
/* RENDERTARGETS: 0,15*/

layout(location = 0) out vec4 color;
layout(location = 1) out vec4 worldpos;
void main() {

  	color = texture(colortex0, texcoord);

#ifndef GF_VOXEL_RT
    float ao=color.a*color.a;
#endif
	color.rgb = pow(color.rgb, vec3(2.2));

		float depth = texture(depthtex1, texcoord).r;
    bool opaqueSky = depth >= 1.0;
#ifdef DISTANT_HORIZONS
    bool dhOpaque = gfDhOpaqueAt(texcoord);
    if (dhOpaque) {
        depth = textureLod(dhDepthTex1, texcoord, 0.0).r;
        opaqueSky = false;
    }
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

  	vec2 light=texture(colortex1, texcoord).rg;
	vec3 encodedNormal = texture(colortex2, texcoord).rgb;
    vec3 normal = normalize((encodedNormal - 0.5) * 2.0);
// Direct solar and lunar lighting, without sky irradiance.
#ifdef Realtime_Sunlight
vec3 sunlightColor = light_color * onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), sun_world);
vec3 moonlightcolor = moon_color* onlyafterT(gfAirSamplePosition(temp_pixel_world_pos), -sun_world);
#else
vec3 sunlightColor = texelFetch(colortex14, ivec2(3,1), 0).rgb;
vec3 moonlightcolor = texelFetch(colortex14, ivec2(3,2), 0).rgb;
#endif
//shadow
vec3 shadow=vec3(1);
vec3 localUp = gfLocalUp(temp_pixel_world_pos);
vec3 sunWaterT = vec3(1.0), receiverLight = sun_world;
{
    vec4 shadowClipPos = shadowProjection * (shadowModelView * vec4(temp_pixel_world_pos, 1.0));
    float invProjW = gbufferProjectionInverse[2][3];
#ifdef DISTANT_HORIZONS
    if (dhOpaque) invProjW = dhProjectionInverse[2][3];
#endif
    GfShadowReceiver receiver = gfScreenReceiver(viewPos.xyz, invProjW, normal);
#if GF_WATER_RENDER_TYPE == 0
    sunWaterT = gfWaterSunlight(shadowClipPos, temp_pixel_world_pos, localUp, receiver, viewPos.z, receiverLight
#ifdef DISTANT_HORIZONS
        , dhOpaque
#endif
    );
#endif
#ifdef DISTANT_HORIZONS
    if (dhOpaque)
        shadow = gfDhReceiveShadow(shadowClipPos, temp_pixel_world_pos, receiver);
    else
#endif
        shadow = gfReceiverShadow(shadowClipPos, receiver, true);
}

//light

float reallight=pow(light.r,2);
reallight=smoothstep(0,1,reallight)*reallight;
	vec3 blocklight =reallight * blocklightColor;
	vec3 sun_sign=shadow;
	bool waterLightIsSun = gfWaterActiveLightIsSun();
if (sun_theta_c < 0.0 || dot(localUp, sun_world) < 0.0)
    sun_sign *= sunCanReachPoint(gfAirSamplePosition(temp_pixel_world_pos), waterLightIsSun ? sun_world : -sun_world);
vec3 sunlight = waterLightIsSun
    ? sun_sign * sunlightColor * clamp(dot(receiverLight, normal), 0.0, 1.0)
    : vec3(0.0);
vec3 moonlight = waterLightIsSun
    ? moonlightcolor * clamp(dot(-sun_world, normal), 0.0, 1.0) * shadow
    : moonlightcolor * clamp(dot(receiverLight, normal), 0.0, 1.0) * shadow;
if (waterLightIsSun) sunlight *= sunWaterT;
else moonlight *= sunWaterT;
vec3 E_light=gfHandLight;
vec3 q=vec3(0,0,0);
vec3 right_hand_light=(E_light/dot(temp_pixel_world_pos-q, temp_pixel_world_pos-q))*clamp(dot(-normalize(temp_pixel_world_pos-q),normal),0,1);
#ifdef GF_VOXEL_RT
    bool traceLocal = true;
#ifdef DISTANT_HORIZONS
    traceLocal = !dhOpaque;
#endif
#ifdef TAA
    traceLocal = traceLocal && texelFetch(colortex6, ivec2(gl_FragCoord.xy), 0).a != 2.0;
#endif
    vec3 indirect = vec3(0.0);
    if (!opaqueSky) indirect = gfVoxelDiffuse(temp_pixel_world_pos, normal, traceLocal);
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

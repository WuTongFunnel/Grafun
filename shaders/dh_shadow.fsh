#version 450 compatibility
#include "/lib/00_globals.glsl"
#define GF_SHADOW_PRESENCE_WRITER
#include "/lib/shadow_presence.glsl"
#if GF_WATER_RENDER_TYPE == 0
#define GRAFUN_WATER_CASTER
#include "/lib/water_shadow.glsl"
#endif

uniform int renderStage;
in vec4 glcolor;
flat in float isWater;
in vec2 gfDhCameraXZ;
flat in vec3 gfDhWaterBaseNormal;
#include "/lib/shadow_caster_depth.glsl"
noperspective in vec3 gfDhCasterClip;
#if GF_SHADOW_BIAS_TYPE == 2
noperspective in vec3 gfDhCasterNormal;
#endif
#if GF_SHADOW_BIAS_TYPE == 1
/* RENDERTARGETS: 0,1 */
layout(location = 1) out vec4 gfNormalColor;
/*
const int shadowcolor1Format = RGBA16F;
*/
const vec4 shadowcolor1ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
#else
/* RENDERTARGETS: 0 */
#endif
layout(location = 0) out vec4 color;

void main()
{
#if GF_SHADOW_BIAS_TYPE != 2
    // Derivatives must run before any lanes discard.
    vec3 dx = dFdx(gfDhCasterClip), dy = dFdy(gfDhCasterClip);
#endif
    if (dot(gfDhCameraXZ, gfDhCameraXZ) < far * far) discard;
    if (isWater <= 0.5 && glcolor.a < 0.1) discard;
#if GF_SHADOW_BIAS_TYPE == 2
    gl_FragDepth = gfShadowCasterDepth(gfDhCasterClip, gfDhCasterNormal);
#else
    mat3 inv = mat3(shadowProjectionInverse);
    vec3 face = cross(inv * dx, inv * dy);
    face *= inversesqrt(max(dot(face, face), 1e-30));
    gl_FragDepth = gfShadowCasterDepth(gfDhCasterClip, face);
#if GF_SHADOW_BIAS_TYPE == 1
    bool transparent = isWater > 0.5 || glcolor.a < 0.999;
    gfNormalColor = transparent ? vec4(0.0) : vec4(face, 1.0);
#endif
#endif
    if (isWater > 0.5) {
#if GF_WATER_RENDER_TYPE == 0
        gfMarkShadowCaster(GF_SHADOW_WATER_BIT);
        color = gfEncodeWaterShadow(gfDhCameraXZ + cameraPosition.xz, gfDhWaterBaseNormal);
        return;
#else
        if (glcolor.a <= 0.0) discard;
        gfMarkShadowCaster(GF_SHADOW_WATER_BIT);
        color = vec4(mix(vec3(1.0), glcolor.rgb, glcolor.a), 0.5);
        return;
#endif
    }

    // DH LODs supply their albedo/opacity through vertex color, not gtexture UVs.
    color = glcolor;

    if (glcolor.a < 0.999 || renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT)
        gfMarkShadowCaster(GF_SHADOW_TRANSPARENT_BIT);
    color.a = 0.5; // Values above 0.75 are reserved for water.
}

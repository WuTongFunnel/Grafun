#version 450 compatibility
#include "/lib/00_globals.glsl"
uniform float far;
#if GF_WATER_RENDER_TYPE == 0
#define GRAFUN_WATER_CASTER
#include "/lib/water_shadow.glsl"
#endif

in vec4 glcolor;
flat in float isWater;
in vec2 gfDhCameraXZ;
#if GF_SHADOW_BIAS_TYPE != 0
#include "/lib/shadow_caster_depth.glsl"
noperspective in vec3 gfDhCasterClip;
#endif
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
#if GF_SHADOW_BIAS_TYPE == 2
    gl_FragDepth = gfShadowCasterDepth(gfDhCasterClip, gfDhCasterNormal);
#elif GF_SHADOW_BIAS_TYPE == 1
    mat3 inv = mat3(shadowProjectionInverse);
    vec3 face = cross(inv * dFdx(gfDhCasterClip), inv * dFdy(gfDhCasterClip));
    face *= inversesqrt(max(dot(face, face), 1e-30));
    gl_FragDepth = gfShadowCasterDepth(gfDhCasterClip, face);
    bool transparent = isWater > 0.5 || glcolor.a < 0.999;
    gfNormalColor = transparent ? vec4(0.0) : vec4(face, 1.0);
#endif
    // DH terrain inside the native far plane must not cast horizon shadows.
    // Keep only the distant-horizon geometry at distances >= far.
    if (length(gfDhCameraXZ) < far)
        discard;
    if (isWater > 0.5) {
#if GF_WATER_RENDER_TYPE == 0
        color = gfEncodeWaterShadow(gfDhCameraXZ + cameraPosition.xz);
        return;
#else
        if (glcolor.a <= 0.0) discard;
        color = vec4(mix(vec3(1.0), glcolor.rgb, glcolor.a), 0.5);
        return;
#endif
    }

    // DH LODs supply their albedo/opacity through vertex color, not gtexture UVs.
    color = glcolor;

    if (color.a < 0.1)
        discard;
    color.a = 0.5; // Values above 0.75 are reserved for water.
}

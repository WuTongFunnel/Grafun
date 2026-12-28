#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"

out vec4 glcolor;
flat out float isWater;
out vec2 gfDhCameraXZ;
flat out vec3 gfDhWaterBaseNormal;
noperspective out vec3 gfDhCasterClip;
#if GF_SHADOW_BIAS_TYPE == 2
noperspective out vec3 gfDhCasterNormal;
#endif

void main()
{
    // Iris DH shaders provide dhMaterialId; mc_Entity is not supported for LODs.
#ifdef DISTANT_HORIZONS
    isWater = (dhMaterialId == DH_BLOCK_WATER) ? 1.0 : 0.0;
#else
    isWater = 0.0;
#endif

    // DH LOD geometry is vertex-colored; it does not use the vanilla block atlas UV.
    glcolor = gl_Color;

    // Match Grafun's native shadow path: unproject to player-relative space,
    // apply the same spherical curvature, then project into the shadow map.
    vec4 p = ftransform();
    p = shadowModelViewInverse * shadowProjectionInverse * p;

    // Keep the original camera-relative XZ position for the native-range
    // cull. Test before spherical_mapping(), so the cutoff uses MC blocks.
    gfDhCameraXZ = p.xz;
    gfDhWaterBaseNormal = mat3(shadowModelViewInverse) * (gl_NormalMatrix * gl_Normal);

    vec4 curvedPosition = spherical_mapping(p);
    gl_Position = shadowProjection * shadowModelView * curvedPosition;

    // Keep the same shadow-map distortion as native Grafun casters.
    gfDhCasterClip = gl_Position.xyz;
#if GF_SHADOW_BIAS_TYPE == 2
    // Used only to undo raster interpolation at the warped texel center.
    vec3 flatNormal = mat3(shadowModelViewInverse) * (gl_NormalMatrix * gl_Normal);
    gfDhCasterNormal = mat3(shadowModelView) * gfBendNormal(p.xyz, flatNormal);
#endif
    gl_Position.xyz = distortShadowClipPos(gl_Position.xyz);
}

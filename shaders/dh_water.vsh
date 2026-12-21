#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
#include "/lib/19_prejitter3d.glsl"
#if GF_WATER_RENDER_TYPE == 0 && defined(GF_WATER_HEIGHT_OFFSET)
#include "/lib/13_water_surface.glsl"
#endif

out vec2 lmcoord;
out vec4 glcolor;
out vec3 normal;
flat out float isWater;

void main()
{
    calculateVertexCommon();
    vec4 playerPos = gl_Vertex;

#if defined(DISTANT_HORIZONS) && GF_WATER_RENDER_TYPE == 0 && defined(GF_WATER_HEIGHT_OFFSET)
    if (dhMaterialId == DH_BLOCK_WATER) playerPos.y += gfWaterHeight(playerPos.xyz);
#endif
    vec3 flatPos = playerPos.xyz;
    playerPos = spherical_mapping(playerPos);
    vec4 viewPos = gbufferModelView * playerPos;
#ifdef DISTANT_HORIZONS
    gl_Position = dhProjection * viewPos;
#ifdef TAA
    vec3 gfWorldPosition = gfCartesianPosition(playerPos);
#endif
    // Iris automatically declares dhMaterialId; do not redeclare.
    isWater = dhMaterialId == DH_BLOCK_WATER ? 1.0 : 0.0;
#else
    gl_Position = gbufferProjection * viewPos;
#ifdef TAA
    vec3 gfWorldPosition = gfCartesianPosition(playerPos);
#endif
    isWater = 1.0;
#endif
 #ifdef TAA
   gl_Position.xy+=(djlitter*gl_Position.w);
   #endif
#ifdef TAA
    gfStorePreJitter3D(gfWorldPosition, gl_Position.w);
#endif
    // Use the same lightmap remapping as the existing native terrain/water.
    lmcoord = gl_MultiTexCoord2.xy;
    lmcoord = lmcoord / (30.0 / 32.0) - (1.0 / 32.0);
    glcolor = gl_Color;
    normal = mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal);
    normal = gfBendNormal(flatPos, normal);
}

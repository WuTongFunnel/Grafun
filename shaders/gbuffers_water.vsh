#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
#include "/lib/19_prejitter3d.glsl"
#if GF_WATER_RENDER_TYPE == 0 && defined(GF_WATER_HEIGHT_OFFSET)
#include "/lib/13_water_surface.glsl"
#endif
const bool colortex1Clear = false;
out vec2 lmcoord;
out vec2 texcoord;
out vec4 glcolor;
out vec3 normal;
attribute vec4 mc_Entity;
flat out float isWater;
flat out float gfIceTag;
void main() {
 isWater = mc_Entity.y == 1.0 ? 1.0 : 0.0;
 gfIceTag = int(mc_Entity.x + 0.5) == 10003 ? 1.0 : 0.0;
	vec4 p= gl_Vertex;
#if GF_WATER_RENDER_TYPE == 0 && defined(GF_WATER_HEIGHT_OFFSET)
    if (isWater > 0.5) p.y += gfWaterHeight(p.xyz);
#endif
    vec4 fp = spherical_mapping(p);
 vec4 viewPos = gbufferModelView * fp;
 gl_Position = gbufferProjection * viewPos;
#ifdef TAA
 vec3 gfWorldPosition = gfCartesianPosition(fp);
#endif
 #ifdef TAA
 gl_Position.xy += djlitter * gl_Position.w;
 #endif
#ifdef TAA
    gfStorePreJitter3D(gfWorldPosition, gl_Position.w);
#endif

	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
	lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	lmcoord = lmcoord / (30.0 / 32.0) - (1.0 / 32.0);
	glcolor = gl_Color;
	normal = gl_NormalMatrix * gl_Normal; // this gives us the normal in view space
normal = mat3(gbufferModelViewInverse) * normal;
    normal = gfBendNormal(p.xyz, normal);

}

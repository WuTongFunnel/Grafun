#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
#include "/lib/19_prejitter3d.glsl"
const bool colortex1Clear = false;
out vec2 lmcoord;
out vec2 texcoord;
out vec4 glcolor;
out vec3 normal;
attribute vec4 mc_Entity;
flat out float isWater;
void main() {
    calculateVertexCommon();
 isWater = mc_Entity.y == 1.0 ? 1.0 : 0.0;
	vec4 p= gl_Vertex;
vec4 fp=spherical_mapping(p);
 vec4 viewPos = gbufferModelView * fp;
 gl_Position = gbufferProjection * viewPos;
 vec3 gfWorldPosition = gfCartesianPosition(fp);
 #ifdef TAA
 gl_Position.xy += djlitter * gl_Position.w;
 #endif
    gfStorePreJitter3D(gfWorldPosition, gl_Position.w);

	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
	lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	lmcoord = lmcoord / (30.0 / 32.0) - (1.0 / 32.0);
	glcolor = gl_Color;
	normal = gl_NormalMatrix * gl_Normal; // this gives us the normal in view space
normal = mat3(gbufferModelViewInverse) * normal; // this converts the normal to world/player space

}

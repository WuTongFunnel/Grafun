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
void main() {
    calculateVertexCommon();
 	vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
	vec4 p = ftransform();
 gl_Position = p;
 vec3 gfWorldPosition = gfBuildWorldPosition(viewPos);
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
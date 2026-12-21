#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/00_globals.glsl"
#include "/lib/11_TAA.glsl"
#include "/lib/19_prejitter3d.glsl"
out vec2 lmcoord;
out vec2 texcoord;
out vec4 glcolor;
out vec3 normal;
void main() {
	vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
#ifdef TAA
 vec3 gfViewPosition = gfBuildViewPosition(viewPos);
#endif
 gl_Position = ftransform();
 #ifdef TAA
 gl_Position.xy += djlitter * gl_Position.w;
 #endif
#ifdef TAA
    gfStorePreJitter3D(gfViewPosition, gl_Position.w);
#endif
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
	lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	lmcoord = lmcoord / (30.0 / 32.0) - (1.0 / 32.0);
	glcolor = gl_Color;
	normal = gl_NormalMatrix * gl_Normal; // this gives us the normal in view space
normal = mat3(gbufferModelViewInverse) * normal; // this converts the normal to world/player space
}
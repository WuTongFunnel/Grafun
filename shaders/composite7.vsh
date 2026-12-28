#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
const bool colortex1Clear = false;
out vec2 texcoord;
#ifdef TAA
flat out vec2 gfFrameJitter;
#endif

void main() {
    calculateVertexCommon();
#ifdef TAA
    gfFrameJitter = djlitter;
#endif
	gl_Position = ftransform();
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}

#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
const bool colortex1Clear = false;
out vec2 texcoord;
#ifdef TAA
flat out vec2 gfFrameJitter;
#endif
flat out vec3 gfViewUp, gfViewForward, gfViewRight;

void main() {
    calculateVertexCommon();
#ifdef TAA
    gfFrameJitter = djlitter;
#endif
    gfSkyViewBasis(gfViewUp, gfViewForward, gfViewRight);
	gl_Position = ftransform();
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}
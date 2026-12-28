#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
const bool colortex1Clear = false;
flat out uint gfSurfacePresence;
#include "/lib/surface_lighting_cache.glsl"
out vec2 texcoord;
#ifdef TAA
flat out vec2 gfFrameJitter;
#endif

void main() {
    calculateVertexCommon();
    gfLoadSurfaceLights();
#ifdef TAA
    gfFrameJitter = djlitter;
#endif
	gl_Position = ftransform();
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}
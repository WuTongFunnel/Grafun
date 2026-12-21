#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
const bool colortex1Clear = false;
out vec2 texcoord;
#ifdef GF_AUTO_WHITE_BALANCE
flat out vec3 gfWhiteGain;
#endif

void main() {
    calculateVertexCommon();
#ifdef GF_AUTO_WHITE_BALANCE
    // Guard against division by zero when a channel is missing.
    gfWhiteGain = 1.0 / max(texelFetch(colortex14, ivec2(7, 1), 0).rgb, vec3(1e-6));
#endif
	gl_Position = ftransform();
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}

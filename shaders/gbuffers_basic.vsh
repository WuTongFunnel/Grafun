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
    // Iris routes selection lines through basic. Restore the camera-relative
    // position of each endpoint before bending it like the terrain.
    vec4 p = gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex);
    vec4 fp = spherical_mapping(p);
    gl_Position = gbufferProjection * (gbufferModelView * fp);
#ifdef TAA
    gl_Position.xy += djlitter * gl_Position.w;
    gfStorePreJitter3D(gfCartesianPosition(fp), gl_Position.w);
#endif
	lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	glcolor = gl_Color;
}

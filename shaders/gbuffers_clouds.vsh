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
vec4 p = gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex);
    vec4 fp = spherical_mapping(p);
    gl_Position = gbufferProjection * (gbufferModelView * fp);
#ifdef TAA
    vec3 gfWorldPosition = gfCartesianPosition(fp);
     gl_Position.xy += djlitter * gl_Position.w;
 #endif
#ifdef TAA
    gfStorePreJitter3D(gfWorldPosition, gl_Position.w);
#endif
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
	glcolor = gl_Color;
}
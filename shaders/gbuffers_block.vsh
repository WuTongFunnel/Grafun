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
    // Block entities can arrive with their model transform baked into the vertex.
    // Recover camera-relative world space before applying the terrain bend.
    vec4 p = gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex);
    vec4 fp = spherical_mapping(p);
    gl_Position = gbufferProjection * (gbufferModelView * fp);
#ifdef TAA
    gl_Position.xy += djlitter * gl_Position.w;
    gfStorePreJitter3D(gfCartesianPosition(fp), gl_Position.w);
#endif
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
	lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	lmcoord = lmcoord / (30.0 / 32.0) - (1.0 / 32.0);
	glcolor = gl_Color;
	normal = gl_NormalMatrix * gl_Normal; // this gives us the normal in view space
normal = mat3(gbufferModelViewInverse) * normal;
    normal = gfBendNormal(p.xyz, normal);
}

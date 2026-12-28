#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
#include "/lib/19_prejitter3d.glsl"

const bool colortex1Clear = false;
out vec2 lmcoord;
out vec2 texcoord;
attribute vec2 mc_midTexCoord;
attribute vec4 mc_Entity;
flat out float gfPlantSunTag;
flat out vec4 gfTerrainUvRect;
out vec4 glcolor;
out vec3 normal;
void main() {
    int gfBlockId = int(mc_Entity.x + 0.5);
    gfPlantSunTag = gfBlockId == 10001 ? 2.0 : (gfBlockId == 10002 ? 3.0 : 1.0);
	vec4 p= gl_Vertex;
vec4 fp=spherical_mapping(p);
 vec4 viewPos = gbufferModelView * fp;
 gl_Position = gbufferProjection * viewPos;
#ifdef TAA
 vec3 gfWorldPosition = gfCartesianPosition(fp);
#endif

 #ifdef TAA
   gl_Position.xy+=(djlitter*gl_Position.w);
   #endif
#ifdef TAA
    gfStorePreJitter3D(gfWorldPosition, gl_Position.w);
#endif
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    // The quad midpoint and corner define the face's atlas rectangle.
    vec2 mid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord, 0.0, 1.0)).xy;
    gfTerrainUvRect = vec4(mid, abs(texcoord - mid));
	lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
	lmcoord = lmcoord / (30.0 / 32.0) - (1.0 / 32.0);
	glcolor = gl_Color;
	normal = gl_NormalMatrix * gl_Normal; // this gives us the normal in view space
normal = mat3(gbufferModelViewInverse) * normal;
    normal = gfBendNormal(p.xyz, normal);

}

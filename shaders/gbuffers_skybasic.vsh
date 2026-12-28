#version 450 compatibility
#define GRAFUN_VERTEX_STAGE

#include "/lib/function.glsl"
#include "/lib/19_prejitter3d.glsl"
const bool colortex1Clear = false;
out vec2 lmcoord;
out vec2 texcoord;
out vec4 glcolor;
out vec3 normal;
uniform int renderStage;
void main() {
    // The actual sky is generated in composite3. All ordinary vanilla sky
    // vertices lie outside the clip volume, producing no rasterized fragments.
    if (renderStage != MC_RENDER_STAGE_RAIN_SNOW) {
        gl_Position = vec4(2.0, 0.0, 0.0, 1.0);
        return;
    }
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
	vec4 p= gl_Vertex;
vec4 fp=spherical_mapping(p);
 vec4 viewPos = gbufferModelView * fp;
 gl_Position = gbufferProjection * viewPos;
#ifdef TAA
 vec3 gfWorldPosition = gfCartesianPosition(fp);
#endif
 #ifdef TAA
 gl_Position.xy += djlitter * gl_Position.w;
 #endif
#ifdef TAA
    gfStorePreJitter3D(gfWorldPosition, gl_Position.w);
#endif

	glcolor = gl_Color;
}

#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"

uniform int renderStage;
#include "/lib/09_vertex_common.glsl"
uniform sampler2D gtexture;
in vec2 texcoord;
in vec4 glcolor;

#ifdef TAA
/* RENDERTARGETS: 0,9,3,6 */
#else
/* RENDERTARGETS: 0,9,3 */
#endif
layout(location = 0) out vec4 color;
layout(location = 2) out vec4 watercolor;
#ifdef TAA
layout(location = 3) out vec4 prevJitter3D;
#endif
void gfSceneColorMain() {
    if (renderStage != MC_RENDER_STAGE_RAIN_SNOW) discard;
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
#ifdef TAA
    vec3 preJitterPosition = gfSamplePreJitter3D();
#endif

#ifdef TAA
    prevJitter3D = vec4(0.0);
#endif
	watercolor=vec4(1,1,1,0);
	color=vec4(0,0,0,1);
	if(renderStage==MC_RENDER_STAGE_RAIN_SNOW)
	{
	color =sunk* texture(gtexture, texcoord) * glcolor;
#ifdef TAA
        prevJitter3D = vec4(preJitterPosition, 1.0);
#endif
	}
}

// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    gfSceneAlphaOut = vec4(color.a, 0.0, 0.0, color.a);
}

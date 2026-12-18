#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
const bool colortex6Clear = true;

uniform int renderStage;
#include "/lib/09_vertex_common.glsl"
uniform sampler2D gtexture;
in vec2 texcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0,3,6 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 watercolor;
layout(location = 2) out vec4 prevJitter3D;
void main() {
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
    vec3 preJitterPosition = gfSamplePreJitter3D();

    prevJitter3D = vec4(0.0);
	watercolor=vec4(1,1,1,0);
	color=vec4(0,0,0,1);
	if(renderStage==MC_RENDER_STAGE_RAIN_SNOW)
	{
	color =sunk* texture(gtexture, texcoord) * glcolor;
        prevJitter3D = vec4(preJitterPosition, 1.0);
	}
}

#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
const bool colortex6Clear = true;

uniform sampler2D lightmap;
uniform sampler2D gtexture;

uniform float alphaTestRef = 0.1;

in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;

/* RENDERTARGETS: 0,6 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 prevJitter3D;

void main() {
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
    vec3 preJitterPosition = gfSamplePreJitter3D();

    prevJitter3D = vec4(preJitterPosition, 2.0);
	color = texture(gtexture, texcoord) * glcolor;
	color *= texture(lightmap, lmcoord);
	if (color.a < alphaTestRef) {
		discard;
	}
}
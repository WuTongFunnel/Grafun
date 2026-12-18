#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
const bool colortex6Clear = true;

uniform sampler2D lightmap;
uniform sampler2D gtexture;

uniform float alphaTestRef = 0.1;

in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;

in vec3 normal;

/* RENDERTARGETS: 0,1,2,6 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 lightmapData;
layout(location = 2) out vec4 encodedNormal;
layout(location = 3) out vec4 prevJitter3D;

void main() {
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
    vec3 preJitterPosition = gfSamplePreJitter3D();

	color = texture(gtexture, texcoord) * glcolor;
	float t=color.a;
	color.a=t;
	lightmapData = vec4(lmcoord, 0.0, 1.0);
encodedNormal = vec4(normal * 0.5 + 0.5, 1.0);
	if (color.a <alphaTestRef) {
		discard;
	}
    prevJitter3D = vec4(preJitterPosition, 1.0);
}
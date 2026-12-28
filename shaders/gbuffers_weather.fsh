#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"

uniform sampler2D lightmap;
uniform sampler2D gtexture;

uniform float alphaTestRef = 0.1;

in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;

#ifdef TAA
/* RENDERTARGETS: 0,9,6 */
#else
/* RENDERTARGETS: 0,9 */
#endif
layout(location = 0) out vec4 color;
#ifdef TAA
layout(location = 2) out vec4 prevJitter3D;
#endif

void gfSceneColorMain() {
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
#ifdef TAA
    vec3 preJitterPosition = gfSamplePreJitter3D();
#endif

#ifdef TAA
    prevJitter3D = vec4(preJitterPosition, 1.0);
#endif
	color = texture(gtexture, texcoord) * glcolor;
	color *= texture(lightmap, lmcoord);
	if (color.a < alphaTestRef) {
		discard;
	}
}
// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    gfSceneAlphaOut = vec4(color.a, 0.0, 0.0, color.a);
}

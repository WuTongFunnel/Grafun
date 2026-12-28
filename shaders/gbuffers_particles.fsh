
#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
const bool colortex1Clear = false;
uniform sampler2D lightmap;
uniform sampler2D gtexture;
// colortex1 is declared by /lib/00_globals.glsl via /lib/19_prejitter3d.glsl.
uniform float alphaTestRef = 0.1;
uniform int renderStage;
// No colortex0 MIP level is used; avoid misleading pack directives.
// colortex14 is accessed by texelFetch at LOD 0: no mipmap required.
/*
const int colortex10Format = RGB16F;
*/
/*
const int colortex12Format = RGBA16F;
*/
in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;

in vec3 normal;
out float gl_FragDepth; 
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
gl_FragDepth = gl_FragCoord.z;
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

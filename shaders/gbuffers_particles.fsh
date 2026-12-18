
#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
const bool colortex6Clear = true;
const bool colortex1Clear = false;
uniform sampler2D lightmap;
uniform sampler2D gtexture;
// colortex1 is declared by /lib/00_globals.glsl via /lib/19_prejitter3d.glsl.
uniform float alphaTestRef = 0.1;
uniform int renderStage;
// No colortex0 MIP level is used; avoid misleading pack directives.
// colortex14 is accessed by texelFetch at LOD 0: no mipmap required.
/*
const int colortex10Format = RGBA16F;
*/
/*
const int colortex12Format = RGBA16F;
*/
in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;

in vec3 normal;
out float gl_FragDepth; 
/* RENDERTARGETS: 0,6 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 prevJitter3D;
void main() {
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
    vec3 preJitterPosition = gfSamplePreJitter3D();

    prevJitter3D = vec4(preJitterPosition, 1.0);
color = texture(gtexture, texcoord) * glcolor;
gl_FragDepth = gl_FragCoord.z;
	if (color.a < alphaTestRef) {
		discard;
	}
}
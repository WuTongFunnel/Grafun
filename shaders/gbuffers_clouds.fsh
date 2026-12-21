#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
/*
const int colortex3Format = RGBA16F;
*/
uniform sampler2D lightmap;
uniform sampler2D gtexture;
uniform float alphaTestRef = 0.1;
uniform float glass;
in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;

in vec3 normal;
#ifdef TAA
/* RENDERTARGETS: 3,4,5,8,6 */
#else
/* RENDERTARGETS: 3,4,5,8 */
#endif
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 lightmapData;
layout(location = 2) out vec4 encodedNormal;
layout(location = 3) out vec4 alpha;
#ifdef TAA
layout(location = 4) out vec4 prevJitter3D;
#endif
void main() {
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
#ifdef TAA
    vec3 preJitterPosition = gfSamplePreJitter3D();
#endif

#ifdef TAA
		prevJitter3D = vec4(preJitterPosition, 1.0);
#endif
	color = texture(gtexture, texcoord) * glcolor;
	color=vec4(1,1,1,1);
	lightmapData = vec4(0,1, 0.0, 1.0);
encodedNormal = vec4(vec3(0,1,0) * 0.5 + 0.5, 1.5);
	alpha=vec4(1.0,1.0,0.0,1.0);
	color.a=1;
	
}
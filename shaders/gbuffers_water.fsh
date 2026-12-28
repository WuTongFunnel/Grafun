#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
/*
const int colortex3Format = RGBA16F;
*/
uniform int renderStage;
uniform sampler2D lightmap;
uniform sampler2D gtexture;
uniform float alphaTestRef = 0.1;
uniform float glass;
in vec2 lmcoord;
in vec2 texcoord;
in vec4 glcolor;
in vec3 normal;
flat in float isWater;
flat in float gfIceTag;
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

	color= vec4(texture(gtexture, texcoord) * glcolor);
		if(renderStage==MC_RENDER_STAGE_RAIN_SNOW)
	{
	color = vec4(0,0,0,1);
	}
	lightmapData = vec4(lmcoord, 0.0, 1.0);
encodedNormal = vec4(normal * 0.5 + 0.5, 1.0);
	// colortex8.b: dedicated water marker, independent of glass/SSR alpha.
    alpha = vec4(color.a, 0.0, 0.0, 1.0);
    color.a = 1.0;
    if (gfIceTag > 0.5) {
        color = vec4(1.0);
        alpha = vec4(1.0, 0.25, 0.0, 1.0);
    }
    else if (isWater > 0.5)
    {
#if GF_WATER_RENDER_TYPE == 0
        color = vec4(1.0);
        alpha = vec4(1.0, 0.0, 1.0, 1.0);
#else
        // Keep the animated atlas RGB times biome tint. R holds the original
        // opacity for source-over compositing, B excludes even wet-weather SSR.
        if (alpha.r <= 0.0) discard;
        alpha.b = 1.0;
#endif
    }
#ifdef TAA
    prevJitter3D = vec4(preJitterPosition, 1.0);
#endif
}
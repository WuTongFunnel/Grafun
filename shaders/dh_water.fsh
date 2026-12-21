
#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
#include "/lib/function.glsl"

in vec2 lmcoord;
in vec4 glcolor;
in vec3 normal;
flat in float isWater;

uniform float far;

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

void main()
{
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
#ifdef TAA
    vec3 preJitterPosition = gfSamplePreJitter3D();
#endif

#ifdef DISTANT_HORIZONS
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);

    vec3 dhViewPos = gfDhViewPosition(
        uv,
        gl_FragCoord.z
    );
	float depth = texture(depthtex1, uv).r;
	if(depth < 1.0) {
		discard;
	}
	if(depth < 1.0) {
		discard;
	}

    // 保留原有不透明深度遮挡
    float nativeDepth =
        textureLod(depthtex0, uv, 0.0).r;

    if (nativeDepth < 1.0 &&
        gfNativeViewZ(uv, nativeDepth) >= dhViewPos.z)
    {
        discard;
    }
#endif

    if (glcolor.a < 0.001)
        discard;

    // Distant Horizons provides vertex tint and opacity, no atlas UVs.
    color = vec4(glcolor.rgb, 1.0);
    alpha = vec4(glcolor.a, 0.0, isWater > 0.5 ? 1.0 : 0.0, 1.0);
#if GF_WATER_RENDER_TYPE == 0
    if (isWater > 0.5) {
        color = vec4(1.0);
        alpha.r = 1.0;
    }
#endif
    lightmapData = vec4(lmcoord, 0.0, 1.0);

    encodedNormal = vec4(
        normal * 0.5 + 0.5,
        1.0
    );

#ifdef TAA
    prevJitter3D = vec4(preJitterPosition, 3.0);
#endif
}

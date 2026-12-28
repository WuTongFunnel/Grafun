#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"

in vec2 lmcoord;
in vec4 glcolor;
in vec3 normal;

#ifdef TAA
/* RENDERTARGETS: 0,9,1,2,3,6 */
#else
/* RENDERTARGETS: 0,9,1,2,3 */
#endif
layout(location = 0) out vec4 color;
layout(location = 2) out vec4 lightmapData;
layout(location = 3) out vec4 encodedNormal;
layout(location = 4) out vec4 watercolor;
#ifdef TAA
layout(location = 5) out vec4 prevJitter3D;
#endif

void gfSceneColorMain()
{
    // Store the interpolated 3D value at this fragment (texcoord); no offset.
#ifdef TAA
    vec3 preJitterPosition = gfSamplePreJitter3D();
#endif

    // Same G-buffer contract as gbuffers_terrain. Grafun's existing deferred
    // lighting, atmosphere and postprocessing shade the LOD later.
    color = vec4(glcolor.rgb, 1.0);
    lightmapData = vec4(lmcoord, 0.0, 1.0);
    encodedNormal = vec4(normal * 0.5 + 0.5, 1.0);
    watercolor = vec4(1.0, 1.0, 1.0, 0.0);
#ifdef TAA
    prevJitter3D = vec4(preJitterPosition, 3.0);
#endif
    // Native opaque draws AFTER DH: never reject here using stale native depth.
}

// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    gfSceneAlphaOut = vec4(color.a, 0.0, 0.0, color.a);
}

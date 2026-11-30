#version 450 compatibility
#define GRAFUN_COMPOSITE10
#include "/lib/function.glsl"
in vec2 texcoord;

#ifdef Bloom
// Keep Iris generating the Bloom mip chain. The final pass now recombines
// this exact mip contribution after scene-only brightness and sharpening.
const bool colortex6MipmapEnabled = true;
#endif

/* RENDERTARGETS:0 */
layout(location = 0) out vec4 finalColor;

void main()
{
    // Preserve the scene before Bloom. final.fsh reconstructs the original
    // Bloom contribution from colortex6 and the separate sun/moon halo.
    finalColor = texture(colortex0, texcoord);
}

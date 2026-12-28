#ifndef GF_FAR_SURFACE_SHADOW_GLSL
#define GF_FAR_SURFACE_SHADOW_GLSL
#include "/lib/surface_pcss.glsl"

#include "/lib/screen_shadow.glsl"

vec3 gfSurfaceVisibility(vec3 viewPos, vec2 cameraXZ, vec4 clip, GfShadowReceiver receiver, bool solar)
{
#ifdef GF_FAR_SCREEN_SHADOWS
    float blend = gfScreenShadowBlend(length(viewPos));
    if (blend >= 1.0) return vec3(gfScreenVisibility(viewPos, ivec2(gl_FragCoord.xy)));
    vec3 mapped = gfSurfacePcss(clip, receiver, solar);
    if (blend <= 0.0) return mapped;
    return mix(mapped, vec3(gfScreenVisibility(viewPos, ivec2(gl_FragCoord.xy))), blend);
#else
    if (gfBeyondShadowRange(cameraXZ)) return vec3(1.0);
    return gfSurfacePcss(clip, receiver, solar);
#endif
}
#endif

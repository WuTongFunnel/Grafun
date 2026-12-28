#version 450 compatibility
#include "/lib/scene_composite.glsl"
/* RENDERTARGETS: 0,9 */
layout(location=0) out vec4 finalcolor;
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/13_water_surface.glsl"
#endif
#include "/lib/main_view_fog.glsl"
void gfSceneColorMain()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    // colortex0 contains the opaque lighting result. Reuse per-pixel results locally.
    vec4 materialFlags = texelFetch(colortex8, pixel, 0);
    GfSceneLayers layers = gfSceneLayers(pixel, texcoord);
    if (layers.front >= 1.0) discard;
    bool backSky = layers.rear >= 1.0;
#if GF_WATER_RENDER_TYPE == 0
    bool special = gfNeedsTransparentPass(layers, materialFlags, isEyeInWater);
#else
    bool special = gfNeedsTransparentPass(layers, materialFlags, 0);
#endif
    if (special) discard;
    vec3 translucentAlphaColor;
    vec3 sceneColor = gfComposeTranslucentBeforeFog(
        materialFlags, gfSceneHdrFetch(colortex0, pixel, 0), pixel, backSky, translucentAlphaColor);
    float opaqueLight = gfOpaqueSkyLight(pixel);
    gfMarkReflection(materialFlags);
    vec3 endpoint = texelFetch(colortex15, pixel, 0).xyz;
    vec3 result = materialFlags.b > 0.5
        ? groundFog(sceneColor, vec3(0.0), endpoint, opaqueLight)
        : gfMainSurfaceFog(sceneColor, pixel, endpoint, opaqueLight);
    finalcolor = vec4(result, 1.0);
}
// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    finalcolor.rgb = gfSceneHdrEncode(finalcolor.rgb);
    gfSceneAlphaOut = vec4(finalcolor.a, 0.0, 0.0, finalcolor.a);
}

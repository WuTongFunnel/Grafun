// Valid from composite1 MRT output through composite9. RGB is camera-relative
// world position. A is positive view depth, zero for an absent layer.
// Read exact texels to avoid blending across silhouettes.
// Keep the unfogged color marker and its consumers in sync across passes.
#ifdef GF_WATER_REFLECTION_FOG_HQ
#if defined(GRAFUN_REFLECTIONS)
#define GF_SEPARATE_REFLECTION_FOG 1
#endif
#endif

vec3 gfFrontPosition(ivec2 pixel)
{
    vec4 front = texelFetch(colortex4, pixel, 0);
    if (front.a > 0.0) return front.xyz;
    return texelFetch(colortex15, pixel, 0).xyz;
}

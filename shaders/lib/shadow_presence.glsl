#ifndef GRAFUN_SHADOW_PRESENCE_GLSL
#define GRAFUN_SHADOW_PRESENCE_GLSL

// A single frame-cleared uint shared by native and DH shadow rasterization.
// Water has its own bit; it is never counted as a glass/translucent caster.
const uint GF_SHADOW_TRANSPARENT_BIT = 1u;
const uint GF_SHADOW_WATER_BIT = 2u;
#ifdef GF_SHADOW_PRESENCE_WRITER
layout(r32ui) coherent uniform uimage2D gfShadowPresence;
void gfMarkShadowCaster(uint bit)
{
    // Only the first surviving fragment needs the atomic OR. Concurrent
    // first writers are safe since the bits are only set, never cleared.
    if ((imageLoad(gfShadowPresence, ivec2(0)).r & bit) == 0u)
        imageAtomicOr(gfShadowPresence, ivec2(0), bit);
}
#endif
uniform usampler2D gfShadowPresenceTex;
#ifdef GF_SURFACE_PRESENCE_INPUT
flat in uint gfSurfacePresence;
#endif
uint gfShadowPresenceBits()
{
#ifdef GF_SURFACE_PRESENCE_INPUT
    return gfSurfacePresence;
#else
    return texelFetch(gfShadowPresenceTex, ivec2(0), 0).r;
#endif
}
bool gfHasWaterShadowCaster()
{
    return (gfShadowPresenceBits() & GF_SHADOW_WATER_BIT) != 0u;
}
bool gfShadowNeedsFrontLayer()
{
    uint bits = gfShadowPresenceBits();
#if GF_WATER_RENDER_TYPE == 0
    // Physical water is handled by its separate optical interface queries.
    return (bits & GF_SHADOW_TRANSPARENT_BIT) != 0u;
#else
    // The legacy tinted-water mode still needs its separate water bit.
    return (bits & (GF_SHADOW_TRANSPARENT_BIT | GF_SHADOW_WATER_BIT)) != 0u;
#endif
}
#endif
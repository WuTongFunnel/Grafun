#ifndef GRAFUN_SSR_DEMAND_GLSL
#define GRAFUN_SSR_DEMAND_GLSL

// Shared with the actual reflection pass: use final visible material flags,
// never a coarse sample of pixels or a previous-frame visibility result.
bool gfReflectionMaterialEligible(vec4 materialFlags, float materialWetness)
{
    bool water = materialFlags.b > 0.5;
#if GF_WATER_RENDER_TYPE == 1
    if (water) return false;
#endif
    if (!water && materialFlags.g > 0.5) return false;
    if (!water && materialFlags.r < 0.001 && materialWetness < 0.01) return false;
    return true;
}

bool gfMaterialUsesSSR(vec4 materialFlags)
{
#ifdef GF_WATER_SKY_ONLY
    return materialFlags.b <= 0.5;
#else
    return true;
#endif
}
#endif

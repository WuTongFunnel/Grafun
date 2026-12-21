#ifndef GRAFUN_WATER_SHADOW_LAYERS_GLSL
#define GRAFUN_WATER_SHADOW_LAYERS_GLSL

// Persistent R32UI atlas. Surface bands swap roles each frame. Only one
// opaque depth competes per ray. The final row describes the previous view.
#ifdef GRAFUN_WATER_QUERY
layout(r32ui) readonly uniform uimage2D gfWaterLayers;
#else
layout(r32ui) uniform uimage2D gfWaterLayers;
#endif
// R x R surfaces share the first R rows. Pack pairs of blocker rows
// side by side below them, keeping even the 8192 atlas within 16384.
const ivec2 gfWaterHeader = ivec2(0, shadowMapResolution * 3 / 2);

ivec2 gfWaterSurfaceOffset(int frame)
{
    return ivec2((frame & 1) * shadowMapResolution, 0);
}

ivec2 gfWaterBlockerPixel(ivec2 pixel)
{
    return ivec2(pixel.x + (pixel.y & 1) * shadowMapResolution,
                 shadowMapResolution + (pixel.y >> 1));
}

uint gfWaterFrameTag(int frame)
{
    return 0x47570000u | (uint(frame) & 65535u);
}

float gfWaterDepthAt(ivec2 pixel)
{
    return uintBitsToFloat(imageLoad(gfWaterLayers, pixel).r);
}

#endif // GRAFUN_WATER_SHADOW_LAYERS_GLSL

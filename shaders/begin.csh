#version 430
#include "/lib/00_globals.glsl"
layout(local_size_x = 16, local_size_y = 16) in;
#ifdef GF_DUAL_WATER_SHADOW
#include "/lib/water_shadow_layers.glsl"
#endif
#ifdef GF_DUAL_WATER_SHADOW
#if shadowMapResolution == 512
// At the smallest supported shadow size, 32x32 groups cover the atlas
// exactly and avoid launching three quarters of idle invocations.
const ivec3 workGroups = ivec3(32, 32, 1);
#else
const ivec3 workGroups = ivec3(64, 64, 1);
#endif
#else
const ivec3 workGroups = ivec3(1, 1, 1);
#endif

// Iris runs begin before shadow. Never clear the previous surface here.
void main()
{
#ifdef GF_DUAL_WATER_SHADOW
    // Cover every option with a fixed Iris dispatch, in coalesced tiles.
    ivec2 start = ivec2(gl_GlobalInvocationID.xy);
    ivec2 stride = ivec2(gl_NumWorkGroups.xy * gl_WorkGroupSize.xy);
    uvec4 farDepth = uvec4(floatBitsToUint(1.0));
    for (int y = start.y; y < shadowMapResolution; y += stride.y) {
        for (int x = start.x; x < shadowMapResolution; x += stride.x) {
            ivec2 pixel = ivec2(x, y);
            imageStore(gfWaterLayers, gfWaterSurfaceOffset(frameCounter) + pixel, farDepth);
            imageStore(gfWaterLayers, gfWaterBlockerPixel(pixel), farDepth);
        }
    }
#endif
}

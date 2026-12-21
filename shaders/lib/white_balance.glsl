// Screen statistics use 256 lanes.
layout(rgba32f) uniform image2D gfWhiteSums;
const uint gfWhiteLanes = gl_WorkGroupSize.x * gl_WorkGroupSize.y;
shared vec3 gfWeightedRGB[gfWhiteLanes];

// Use the same operation within lanes, across lanes and across tiles.
vec3 gfCombineWhite(vec3 a, vec3 b)
{
#if GF_WHITE_BALANCE_TYPE == 1
    return max(a, b);
#else
    // The mean's pixel count cancels during luminance normalization.
    return a + b;
#endif
}

vec3 gfReduceWhite(vec3 value)
{
    uint lane = gl_LocalInvocationIndex;
    gfWeightedRGB[lane] = value;
    barrier();
    for (uint stride = gfWhiteLanes / 2u; stride > 0u; stride >>= 1u) {
        if (lane < stride)
            gfWeightedRGB[lane] = gfCombineWhite(gfWeightedRGB[lane], gfWeightedRGB[lane + stride]);
        barrier();
    }
    return gfWeightedRGB[0];
}

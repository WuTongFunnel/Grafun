#version 430
#include "/lib/setting.glsl"

#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;
#include "/lib/white_balance.glsl"
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
#endif
const ivec3 workGroups = ivec3(1, 1, 1);

layout(r32ui) readonly uniform uimage2D cimage1;
layout(rgba32f) writeonly uniform image2D cimage2;
uniform float nightVision;

void main()
{
    vec3 white = vec3(0.0, 0.0, 1.0);
#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
    ivec2 size = imageSize(gfWhiteSums);
    vec3 sum = vec3(0.0);
    for (int i = int(gl_LocalInvocationIndex); i < size.x * size.y; i += 256)
        sum = gfCombineWhite(sum, imageLoad(gfWhiteSums, ivec2(i % size.x, i / size.x)).rgb);
    sum = gfReduceWhite(sum);
    if (gl_LocalInvocationIndex != 0u) return;
    float Y = dot(sum, vec3(0.2126, 0.7152, 0.0722));
    // Zero signals an unmeasurable frame to the temporal filter.
    white = Y > 1e-6 && !isinf(Y) ? sum / Y : vec3(0.0);
#endif
    const float sunk = 1000.0;
    float meterScale = sunk * (0.18 / 0.5);
#if GRAFUN_CAMERA_METERING_RANGE == 1
    float minL = meterScale * GRAFUN_CAMERA_WIDE_MIN_SCALE;
    float maxL = meterScale * GRAFUN_CAMERA_WIDE_MAX_SCALE;
#else
    float minL = meterScale * GRAFUN_SHARED_METER_MIN_SCALE;
    float maxL = meterScale * GRAFUN_SHARED_METER_MAX_SCALE;
#endif
    if (nightVision != 0.0) minL = meterScale * GRAFUN_NIGHT_VISION_MIN_SCALE;
    maxL = max(maxL, minL);
    float logMin = log2(max(minL, 1e-20));
    float logMax = log2(max(maxL, minL + 1e-20));

    float histogram[64];
    float totalSamples = 0.0;
    for (int i = 0; i < 64; ++i)
    {
        histogram[i] = float(imageLoad(cimage1, ivec2(i, 0)).r);
        totalSamples += histogram[i];
    }

    // Remove the darkest 2 percent, starting at the lowest bin.
    float trimLow = totalSamples * 0.02;
    for (int i = 0; i < 64; ++i)
    {
        float removed = min(histogram[i], trimLow);
        histogram[i] -= removed;
        trimLow -= removed;
    }

    // Remove the brightest 2 percent, starting at the highest bin.
    float trimHigh = totalSamples * 0.02;
    for (int i = 63; i >= 0; --i)
    {
        float removed = min(histogram[i], trimHigh);
        histogram[i] -= removed;
        trimHigh -= removed;
    }

    float weightedLogSum = 0.0;
    float retainedSamples = 0.0;
    for (int i = 0; i < 64; ++i)
    {
        float binCenter = logMin + (float(i) + 0.5) / 64.0 * (logMax - logMin);
        weightedLogSum += binCenter * histogram[i];
        retainedSamples += histogram[i];
    }

    float result = retainedSamples > 0.0
        ? weightedLogSum / retainedSamples
        : 0.5 * (logMin + logMax);
    imageStore(cimage2, ivec2(0, 0), vec4(result, white));
}

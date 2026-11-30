#version 430
#include "/lib/setting.glsl"

layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

layout(r32ui) readonly uniform uimage2D cimage1;
layout(rgba32f) writeonly uniform image2D cimage2;
uniform float nightVision;

void main()
{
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
    imageStore(cimage2, ivec2(0, 0), vec4(result, 0.0, 0.0, 1.0));
}

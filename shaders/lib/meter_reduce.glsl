// Only the cache pixel for the corresponding statistic executes each reduction.
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
uniform usampler2D cSampler1;
float gfMeterLogAverage()
{
    const float sunk = GF_SCENE_LIGHT_SCALE;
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
        histogram[i] = float(texelFetch(cSampler1, ivec2(i, 0), 0).r);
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
    return result;
}
#endif

#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
layout(rgba32f) readonly uniform image2D gfWhiteSums;
vec3 gfWhiteTarget()
{
    vec3 sum = vec3(0.0);
    ivec2 size = imageSize(gfWhiteSums);
    for (int y = 0; y < size.y; ++y)
    for (int x = 0; x < size.x; ++x) {
        vec3 partial = imageLoad(gfWhiteSums, ivec2(x,y)).rgb;
#if GF_WHITE_BALANCE_TYPE == 1
        sum = max(sum, partial);
#else
        sum += partial;
#endif
    }
    float Y = dot(sum, vec3(0.2126, 0.7152, 0.0722));
    return Y > 1e-6 && !isinf(Y) ? sum / Y : vec3(0.0);
}
#endif

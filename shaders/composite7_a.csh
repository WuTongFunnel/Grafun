#version 430
#include "/lib/setting.glsl"

// Full-resolution histogram build. No Mipmap and no fixed-grid subsampling.
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

uniform sampler2D colortex7;
uniform float nightVision;
layout(r32ui) uniform uimage2D cimage1;
shared uint localHistogram[64];

void main()
{
    uint localIndex = gl_LocalInvocationIndex;
    if (localIndex < 64u) localHistogram[localIndex] = 0u;
    barrier();

    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = textureSize(colortex7, 0);
    bool validPixel = pixel.x < size.x && pixel.y < size.y;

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

    if (validPixel)
    {
        float logLuminance = texelFetch(colortex7, pixel, 0).r;
        logLuminance = clamp(logLuminance, logMin, logMax);
        float normalizedValue = (logLuminance - logMin) / max(logMax - logMin, 1e-6);
        uint binIndex = uint(min(int(normalizedValue * 64.0), 63));
        atomicAdd(localHistogram[binIndex], 1u);
    }

    barrier();
    if (localIndex < 64u)
    {
        uint groupCount = localHistogram[localIndex];
        if (groupCount > 0u)
            imageAtomicAdd(cimage1, ivec2(int(localIndex), 0), groupCount);
    }
}

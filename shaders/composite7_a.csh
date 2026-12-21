#version 430
#include "/lib/setting.glsl"

// Full-resolution histogram build. No Mipmap and no fixed-grid subsampling.
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
#include "/lib/white_balance.glsl"
const ivec3 workGroups = ivec3(64, 64, 1);
uniform sampler2D colortex0;
#if GF_WHITE_BALANCE_TYPE == 0
uniform mat4 gbufferProjectionInverse;
#endif
#else
const vec2 workGroupsRender = vec2(1.0, 1.0);
#endif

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

    // Stride over the full frame, including partial tiles at odd resolutions.
#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
    vec3 weighted = vec3(0.0);
    ivec2 stepSize = ivec2(gl_NumWorkGroups.xy * gl_WorkGroupSize.xy);
    for (int y = pixel.y; y < size.y; y += stepSize.y)
    for (int x = pixel.x; x < size.x; x += stepSize.x)
#else
    if (pixel.x < size.x && pixel.y < size.y)
#endif
    {
#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
        ivec2 coord = ivec2(x, y);
        vec3 rgb = texelFetch(colortex0, coord, 0).rgb;
        if (!any(isnan(rgb)) && !any(isinf(rgb))) {
            rgb = max(rgb, vec3(0.0));
#if GF_WHITE_BALANCE_TYPE == 0
            vec2 ndc = (vec2(coord) + 0.5) * (2.0 / vec2(size)) - 1.0;
            vec3 ray = (gbufferProjectionInverse * vec4(ndc, 1.0, 1.0)).xyz;
            rgb *= max(-normalize(ray).z, 0.0);
#endif
            weighted = gfCombineWhite(weighted, rgb);
        }
        float logLuminance = texelFetch(colortex7, coord, 0).r;
#else
        float logLuminance = texelFetch(colortex7, pixel, 0).r;
#endif
        logLuminance = clamp(logLuminance, logMin, logMax);
        float normalizedValue = (logLuminance - logMin) / max(logMax - logMin, 1e-6);
        uint binIndex = uint(min(int(normalizedValue * 64.0), 63));
        atomicAdd(localHistogram[binIndex], 1u);
    }

#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
    vec3 partial = gfReduceWhite(weighted);
    if (localIndex == 0u)
        imageStore(gfWhiteSums, ivec2(gl_WorkGroupID.xy), vec4(partial, 0.0));
#endif
    barrier();
    if (localIndex < 64u)
    {
        uint groupCount = localHistogram[localIndex];
        if (groupCount > 0u)
            imageAtomicAdd(cimage1, ivec2(int(localIndex), 0), groupCount);
    }
}

#version 430
#include "/lib/setting.glsl"
#include "/lib/extended_hdr.glsl"
uniform int frameCounter;

// Stratified exposure histogram: one rotating representative per 2x2 cell.
// Full-resolution white-balance statistics retain their original separate loop.
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
#include "/lib/white_balance.glsl"
const ivec3 workGroups = ivec3(16, 16, 1);
uniform sampler2D colortex0;
#if GF_WHITE_BALANCE_TYPE == 0
uniform mat4 gbufferProjectionInverse;
#endif
#else
#if defined(GRAFUN_CAMERA_AUTO_EXPOSURE) || (defined(GF_PHOTON_NOISE) && GF_PHOTON_COUNT > 0)
// Meter one representative per 2x2 cell; merge once per group.
const vec2 workGroupsRender = vec2(0.5, 0.5);
#else
const ivec3 workGroups = ivec3(0, 1, 1);
#endif
#endif

#if !defined(GRAFUN_CAMERA_AUTO_EXPOSURE) && (!defined(GF_AUTO_WHITE_BALANCE) || GF_WHITE_BALANCE_TYPE == 3)
void gfMeterFrame() {}
#else
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
uniform sampler2D colortex7;
uniform float nightVision;
layout(r32ui) uniform uimage2D cimage1;
shared uint localHistogram[64];
#endif

void gfMeterFrame()
{
    uint localIndex = gl_LocalInvocationIndex;
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
    if (localIndex < 64u) localHistogram[localIndex] = 0u;
    barrier();

    ivec2 size = textureSize(colortex7, 0);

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

#else
    ivec2 size = textureSize(colortex0, 0);
#endif
    ivec2 stepSize = ivec2(gl_NumWorkGroups.xy * gl_WorkGroupSize.xy);

#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
    // Each tile contributes its exact covered pixel count, including odd edges.
    // Neighboring tiles use different phases to avoid global checkerboard bias.
    // Over four frames a static full tile visits each pixel once.
    ivec2 tileSize = (size + ivec2(1)) / 2;
    int framePhase = frameCounter & 3;
    for (int y = pixel.y; y < tileSize.y; y += stepSize.y)
    for (int x = pixel.x; x < tileSize.x; x += stepSize.x) {
        ivec2 base = ivec2(x,y) * 2;
        ivec2 extent = min(ivec2(2), size - base);
        int pattern = (x & 1) | ((y & 1) << 1);
        int phase = (framePhase + pattern) & 3;
        ivec2 offset = min(ivec2(phase & 1, (phase >> 1) & 1), extent - 1);
        ivec2 coord = base + offset;
        float logLuminance = texelFetch(colortex7, coord, 0).r;
        logLuminance = clamp(logLuminance, logMin, logMax);
        float normalizedValue = (logLuminance - logMin) / max(logMax - logMin, 1e-6);
        uint binIndex = uint(clamp(int(normalizedValue * 64.0), 0, 63));
        atomicAdd(localHistogram[binIndex], uint(extent.x * extent.y));
    }
#endif

#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
    vec3 weighted = vec3(0.0);
    ivec2 whiteSize = textureSize(colortex0, 0);
    for (int y = pixel.y; y < whiteSize.y; y += stepSize.y)
    for (int x = pixel.x; x < whiteSize.x; x += stepSize.x) {
        ivec2 coord = ivec2(x,y);
        vec3 rgb = gfSceneHdrFetch(colortex0, coord, 0).rgb;
        if (!any(isnan(rgb)) && !any(isinf(rgb))) {
            rgb = max(rgb, vec3(0.0));
#if GF_WHITE_BALANCE_TYPE == 0
            vec2 ndc = (vec2(coord) + 0.5) * (2.0 / vec2(whiteSize)) - 1.0;
            vec3 ray = (gbufferProjectionInverse * vec4(ndc, 1.0, 1.0)).xyz;
            rgb *= max(-normalize(ray).z, 0.0);
#endif
            weighted = gfCombineWhite(weighted, rgb);
        }
    }
#endif

#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE != 3
    vec3 partial = gfReduceWhite(weighted);
    if (localIndex == 0u)
        imageStore(gfWhiteSums, ivec2(gl_WorkGroupID.xy), vec4(partial, 0.0));
#endif
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
#if !defined(GF_AUTO_WHITE_BALANCE) || GF_WHITE_BALANCE_TYPE == 3
    // Without the white-balance reduction, explicitly synchronize the
    // histogram lanes. Otherwise gfReduceWhite has already synchronized
    // every lane after the final pixel update.
    barrier();
#endif
    if (localIndex < 64u)
    {
        uint groupCount = localHistogram[localIndex];
        if (groupCount > 0u)
            imageAtomicAdd(cimage1, ivec2(int(localIndex), 0), groupCount);
    }
#endif
}
#endif

#if defined(GF_PHOTON_NOISE) && GF_PHOTON_COUNT > 0
#include "/lib/photon_generate.glsl"
#endif
void main()
{
    gfMeterFrame();
#if defined(GF_PHOTON_NOISE) && GF_PHOTON_COUNT > 0
    gfGenerateNoise();
#endif
}

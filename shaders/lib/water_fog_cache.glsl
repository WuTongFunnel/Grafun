#ifndef GRAFUN_WATER_FOG_CACHE_GLSL
#define GRAFUN_WATER_FOG_CACHE_GLSL

#if defined(GF_HALF_RES_WATER_FOG) && GF_WATER_RENDER_TYPE == 0
#include "/lib/camera_fog_images.glsl"

// Reconstruct a camera-path water-fog segment from the half-resolution cache.
// surface=false is camera-to-opaque underwater fog; surface=true is the
// submerged camera-to-water-interface segment. Alpha stores a signed
// log2(1+distance) tag so depth edges reject unrelated neighbours.
bool gfReadHalfResolutionWaterFog(ivec2 pixel, bool surface, vec3 endpoint,
                                  out vec3 transmittance, out vec3 inScatteredLight)
{
    transmittance = vec3(1.0);
    inScatteredLight = vec3(0.0);
    ivec2 fogSize = imageSize(gfCameraFogTransport);
    if (any(lessThanEqual(fogSize, ivec2(0)))) return false;

    ivec2 sceneSize = textureSize(depthtex0, 0);
    vec2 fogCoord = (vec2(pixel) + 0.5) * (vec2(fogSize) / vec2(sceneSize)) - 0.5;
    ivec2 base = ivec2(floor(fogCoord));
    vec2 fraction = fract(fogCoord);
    float endpointDistance = length(endpoint);
    float depthTolerance = max(0.5, endpointDistance * 0.02);
    float totalWeight = 0.0;
    vec3 transportSum = vec3(0.0);
    vec3 scatterSum = vec3(0.0);

    for (int y = 0; y < 2; ++y) {
        float weightY = y == 0 ? 1.0 - fraction.y : fraction.y;
        for (int x = 0; x < 2; ++x) {
            float weight = (x == 0 ? 1.0 - fraction.x : fraction.x) * weightY;
            // The bilateral depth factor can only decrease this weight.
            if (weight <= 1e-6) continue;
            ivec2 samplePixel = clamp(base + ivec2(x, y), ivec2(0), fogSize - 1);
            vec4 packedTransport = imageLoad(gfCameraFogTransport, samplePixel);
            if (abs(packedTransport.a) < 1e-5) continue;

            bool sampleSurface = packedTransport.a < 0.0;
            if (sampleSurface != surface) continue;

            float sampleDistance = exp2(abs(packedTransport.a)) - 1.0;
            weight *= exp(-abs(sampleDistance - endpointDistance) / depthTolerance);
            if (weight <= 1e-6) continue;

            transportSum += packedTransport.rgb * weight;
            scatterSum += imageLoad(gfCameraFogScatter, samplePixel).rgb * weight;
            totalWeight += weight;
        }
    }

    if (totalWeight <= 1e-5) return false;
    transmittance = transportSum / totalWeight;
    inScatteredLight = scatterSum / totalWeight;
    return true;
}
#endif

#endif // GRAFUN_WATER_FOG_CACHE_GLSL

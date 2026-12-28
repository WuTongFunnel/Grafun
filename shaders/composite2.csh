#version 430
#include "/lib/setting.glsl"


#if defined(GF_HALF_RES_FOG) || (defined(GF_HALF_RES_WATER_FOG) && GF_WATER_RENDER_TYPE == 0)
#define GF_SKY_COMPUTE
#ifdef GF_HALF_RES_FOG
#define GF_GROUND_FOG_COMPUTE_STAGE
#define GF_READ_GROUND_FOG_VIEW
#endif
#if defined(GF_HALF_RES_WATER_FOG) && GF_WATER_RENDER_TYPE == 0
#define GF_WATER_FOG_COMPUTE_STAGE
#endif
#include "/lib/function.glsl"
#include "/lib/scene_positions.glsl"
#include "/lib/scene_layers.glsl"
#ifdef GF_HALF_RES_FOG
#include "/lib/16_ground_fog.glsl"
#endif
#if defined(GF_HALF_RES_WATER_FOG) && GF_WATER_RENDER_TYPE == 0
#include "/lib/water_fog.glsl"
#elif GF_WATER_RENDER_TYPE == 0
uniform int isEyeInWater;
#endif

layout(rgba16f) uniform writeonly image2D gfCameraFogTransport;
layout(rgba16f) uniform writeonly image2D gfCameraFogScatter;

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

void main()
{
    ivec2 fogPixel = ivec2(gl_GlobalInvocationID.xy);
#if defined(GF_HALF_RES_FOG) && defined(GF_HALF_RES_WATER_FOG) && GF_WATER_RENDER_TYPE == 0
    ivec2 fogSize = imageSize(gfCameraFogTransport);
#elif defined(GF_HALF_RES_FOG)
#if GF_WATER_RENDER_TYPE == 0
    if (isEyeInWater == 1) return;
#endif
    ivec2 fogSize = imageSize(gfCameraFogTransport);
#else
    if (isEyeInWater != 1) return;
    ivec2 fogSize = imageSize(gfCameraFogTransport);
#endif
    if (any(greaterThanEqual(fogPixel, fogSize))) return;
    ivec2 sceneSize = textureSize(depthtex0, 0);
    ivec2 pixel = min(fogPixel * 2 + 1, sceneSize - 1);
    vec2 uv = (vec2(pixel) + 0.5) / vec2(sceneSize);
    GfSceneLayers layers = gfSceneLayers(pixel, uv);
#ifdef DISTANT_HORIZONS
    bool frontSky = layers.front == 1.0;
#else
    bool frontSky = layers.front >= 0.999999;
#endif
    bool hasTransparentLayer = layers.translucent;
#if defined(GF_HALF_RES_FOG) && defined(GF_GROUND_FOG_LUT)
    // Sky reads the directional LUT directly, not the half-resolution cache.
    if (!hasTransparentLayer && frontSky
#if GF_WATER_RENDER_TYPE == 0
        && isEyeInWater != 1
#endif
    ) {
        imageStore(gfCameraFogTransport, fogPixel, vec4(1.0, 1.0, 1.0, 0.0));
        imageStore(gfCameraFogScatter, fogPixel, vec4(0.0));
        return;
    }
#endif
    calculateVertexCommon();

#ifdef GF_HALF_RES_FOG
#if GF_WATER_RENDER_TYPE == 0
    // The submerged camera path exits before the air-cache lookup.
    if (isEyeInWater != 1)
#endif
    {
        vec4 transport = vec4(1.0, 1.0, 1.0, 0.0);
        vec4 scatter = vec4(0.0);
        if (!hasTransparentLayer && frontSky) {
            // Cache the main-view sky fog separately from the sky radiance.
            // Negative alpha marks a sky sample for the bilateral upsample.
#ifndef GF_GROUND_FOG_LUT
            vec3 skyDirection = normalize(texelFetch(colortex15, pixel, 0).xyz);
            vec3 transmittance, inScatteredLight;
            gfSkyLocalFogFactors(vec3(0.0), skyDirection, vec3(0.0),
                                 false, GF_SKY_LOCAL_FOG_USE_SHADOWS, transmittance, inScatteredLight);
            transport = vec4(transmittance, -1.0);
            scatter = vec4(inScatteredLight, 0.0);
#endif
            // With the LUT on, the final sky pass samples it directly.
            // Keep the half-resolution texel invalid for nearby terrain.
        } else if (!hasTransparentLayer && !frontSky) {
            vec4 materialFlags = texelFetch(colortex8, pixel, 0);
            if (materialFlags.b <= 0.5) {
                vec3 surfacePosition = texelFetch(colortex15, pixel, 0).xyz;
                float surfaceDistance = length(surfacePosition);
                if (surfaceDistance > 1e-4) {
                    float skylight = texelFetch(colortex1, pixel, 0).g;
                    vec3 earlyOutColor = gfSceneHdrFetch(colortex0, pixel, 0).rgb;
                    if (materialFlags.g > 0.5) {
                        earlyOutColor = 0.5 * gfHdrFetch(colortex12, pixel, 0).rgb
                                      + 0.48 * earlyOutColor;
                    } else if (layers.rear != 1.0) {
                        vec3 tint = texelFetch(colortex3, pixel, 0).rgb;
                        if (materialFlags.r != 0.0) {
                            earlyOutColor = pow(tint, vec3(2.2)) * earlyOutColor
                                          + gfHdrFetch(colortex12, pixel, 0).rgb * materialFlags.r;
                        } else if (any(notEqual(tint, vec3(1.0)))) {
                            earlyOutColor *= pow(tint, vec3(2.2));
                        }
                    }
                    vec3 transmittance, inScatteredLight;
                    gfGroundFogFactors(vec3(0.0), surfacePosition, skylight * skylight,
                                       earlyOutColor, true,
                                       transmittance, inScatteredLight);
                    transport = vec4(transmittance, log2(1.0 + surfaceDistance));
                    scatter = vec4(inScatteredLight, 0.0);
                }
            }
        }
        imageStore(gfCameraFogTransport, fogPixel, transport);
        imageStore(gfCameraFogScatter, fogPixel, scatter);
    }
#endif

#if defined(GF_HALF_RES_WATER_FOG) && GF_WATER_RENDER_TYPE == 0
    // Only underwater consumers read this cache. Fill every texel on entry.
    if (isEyeInWater == 1) {
        vec4 transport = vec4(1.0, 1.0, 1.0, 0.0);
        vec4 scatter = vec4(0.0);
        {
            vec4 materialFlags = texelFetch(colortex8, pixel, 0);
            bool valid = false;
            bool surface = false;
            vec3 endpoint = vec3(0.0);
            if (!hasTransparentLayer && !frontSky) {
                endpoint = texelFetch(colortex15, pixel, 0).xyz;
                valid = dot(endpoint, endpoint) > 1e-8;
            } else if (hasTransparentLayer && !frontSky && materialFlags.b > 0.5) {
                endpoint = gfFrontPosition(pixel);
                surface = true;
                valid = dot(endpoint, endpoint) > 1e-8;
            }
            if (valid) {
                float endpointDistance = length(endpoint);
                if (endpointDistance > 1e-4) {
                    vec3 inScatteredLight = gfWaterFog(vec3(0.0), vec3(0.0), endpoint, surface);
                    vec3 transmittance = gfWaterTransmission(endpointDistance);
                    float tag = log2(1.0 + endpointDistance);
                    transport = vec4(transmittance, surface ? -tag : tag);
                    scatter = vec4(inScatteredLight, 0.0);
                }
            }
        }
        imageStore(gfCameraFogTransport, fogPixel, transport);
        imageStore(gfCameraFogScatter, fogPixel, scatter);
    }
#endif
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
// Keep the paired fragment pass and its synchronization without launching lanes.
const ivec3 workGroups = ivec3(0, 1, 1);
void main() {}
#endif

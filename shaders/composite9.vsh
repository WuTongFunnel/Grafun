#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#define GRAFUN_COMPOSITE8
#define GRAFUN_COMPOSITE9
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"

out vec2 texcoord;
flat out float gfExposureScale;

#ifdef Sun_Bloom
flat out vec3 gfLensSunlight, gfLensMoonTransfer;
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/scene_positions.glsl"
#ifdef GF_DUAL_WATER_SHADOW
#include "/lib/water_shadow_query.glsl"
#endif
#include "/lib/water_absorption.glsl"
#include "/lib/water_fresnel.glsl"
#include "/lib/water_shadow_entry.glsl"
#ifdef GF_DUAL_WATER_SHADOW
flat out vec3 gfBloomSunDirection;
#endif

// Sample disc coverage and RGB transmission once per fullscreen vertex.
// Negative alpha tags the visible disc and carries its Fresnel transmission.
// Opaque hits on the disc count toward the area but contribute no light.
bool gfWaterLensSamples(vec2 sunUv, out vec3 transfer)
{
    vec2 jitter = vec2(0.0);
#ifdef TAA
    jitter = 0.5 * djlitter;
#endif
    ivec2 size = textureSize(colortex0, 0);
    ivec2 center = ivec2(floor((sunUv + jitter) * vec2(size)));
    if (any(lessThan(center, ivec2(-1))) || any(greaterThan(center, size))) return false;

    vec3 sum = vec3(0.0);
    float samples = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            ivec2 p = center + ivec2(x, y);
            if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) continue;
            vec3 pos = gfFrontPosition(p);
            if (dot(pos, pos) <= 1e-8) continue;
            float interfaceT = -texelFetch(colortex0, p, 0).a;
            if (interfaceT > 0.0) {
                sum += onlyafterT(pos, sun_world) * interfaceT * gfWaterTransmission(length(pos));
            } else {
                // Match composite4's precise ray at the disc rim, including TAA.
                vec3 dir = normalize(pos);
#ifdef GF_DUAL_WATER_SHADOW
                dir = gfFlatWaterAirRay(dir);
#endif
                if (!gfInsideSunDisc(dir)) continue;
            }
            samples += 1.0;
        }
    }
    if (samples == 0.0) return false;
    transfer = sum / samples;
    return true;
}

// Resolve an offscreen or subpixel disc from the shadow maps. Use the same
// Fresnel and RGB extinction as for visible solar pixels.
vec3 gfWaterLensFallback(vec3 waterDir)
{
    vec3 visibility = gfCameraShadow;
    float path;
    vec3 entry;
#ifdef GF_DUAL_WATER_SHADOW
    GfWaterRay ray;
    if (gfWaterRayAt(vec3(0.0), gfPointReceiver(), gfWaterActiveLightDirection(), ray)) {
        path = ray.path;
        entry = ray.entryPos;
        visibility = ray.visibility * gfPointShadow(ray.airClip, true);
    } else
#endif
    {
        vec4 clip = shadowProjection * shadowModelView[3];
        vec4 caster;
        float airPath;
        if (!gfWaterShadowEntry(clip, caster, airPath)) return vec3(0.0);
        path = airPath * sun_world.y / max(waterDir.y, 1e-6);
        entry = waterDir * path;
    }
#ifdef GRAFUN_REFLECTIONS
    visibility *= 1.0 - grafunWaterFresnel(waterDir.y);
#endif
    return visibility * onlyafterT(entry, sun_world) * gfWaterTransmission(path);
}
#endif
#endif

void main() {
    calculateVertexCommon();
    gfExposureScale = 0.18 / pow(2.0, gfExposureDivisor - GRAFUN_EXPOSURE_COMPENSATION);
#ifdef Sun_Bloom
#ifdef GF_DUAL_WATER_SHADOW
    gfBloomSunDirection = sun_world;
#endif
    vec3 transfer;
#if GF_WATER_RENDER_TYPE == 0
    if (isEyeInWater == 1) {
        transfer = vec3(0.0);
        if (sun_world.y > 0.0) {
            vec3 waterDir = sun_world;
#ifdef GF_DUAL_WATER_SHADOW
            waterDir = gfWaterSunDirection(sun_world);
            gfBloomSunDirection = waterDir;
#endif
            vec3 viewDir = mat3(gbufferModelView) * waterDir;
            vec4 projected = gbufferProjection * vec4(viewDir, 0.0);
            gfSunUv = abs(projected.w) > 1e-6 ? projected.xy / projected.w * 0.5 + 0.5 : vec2(-2.0);
            if (projected.w <= 1e-6 || !gfWaterLensSamples(gfSunUv, transfer))
                transfer = gfWaterLensFallback(waterDir);
        }
    } else
#endif
    {
        vec3 visibility = sunAngle > 0.5 ? vec3(gfSunVisibilityAtCamera) : gfCameraShadow;
        transfer = onlyafterT(vec3(0.0), sun_world) * visibility;
    }
    // Integrated direct sunlight, in linear RGB. Exposure is applied in
    // gfApplyComposite10FromTaa after all lens shapes have been combined.
    gfLensSunlight = light_color * transfer;
    gfLensMoonTransfer = vec3(0.0);
    if (sunAngle > 0.5 && dot(center_world, gfMoonCore) > 0.0) {
        vec3 moonDir = normalize(gfMoonCore);
        gfLensMoonTransfer = gfCameraShadow * onlyafterT(vec3(0.0), moonDir)
            * sunCanReachPoint(vec3(0.0), moonDir);
    }
#endif
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}

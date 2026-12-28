#version 450 compatibility
#include "/lib/scene_composite.glsl"
/* RENDERTARGETS: 0,9 */
layout(location=0) out vec4 finalcolor;
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/13_water_surface.glsl"
#if defined(GF_WATER_REFRACTION) && GF_REFRACTION_TYPE == 0
#define GF_TRACE_OPAQUE
#ifdef GF_FAR_SCREEN_SHADOWS
#define gfDepthTiles gfShadowTiles
#else
#define GF_REFRACTION_DEMAND
#endif
#include "/lib/scene_trace.glsl"
#ifdef GF_FAR_SCREEN_SHADOWS
#undef gfDepthTiles
#endif
#endif
#include "/lib/water_fog.glsl"
#include "/lib/water_fog_cache.glsl"
#endif
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_shell.glsl"
#endif
#if defined(GF_WATER_REFRACTION) && GF_WATER_RENDER_TYPE == 0
bool gfWaterRefractionSky(ivec2 p)
{
    // Depth, material, position and color must refer to the exact same texel.
    if (texelFetch(depthtex1, p, 0).r < 1.0) return false;
#ifdef DISTANT_HORIZONS
    return texelFetch(dhDepthTex1, p, 0).r >= 1.0;
#else
    return true;
#endif
}
#if GF_REFRACTION_TYPE == 1
// One plane intersection and one projection. Use a local horizontal bed
// below water and a view-facing background plane above the interface.
vec4 gfAnalyticHit(vec3 surface, vec3 dir, vec3 rear, vec3 interfaceNormal, bool intoWater)
{
    vec3 axis = intoWater ? -interfaceNormal : normalize(surface);
    float cosine = dot(dir, axis);
    if (cosine <= 0.001) return vec4(0.0);
    float travel = dot(rear - surface, axis) / cosine;
    if (travel <= 0.005 || travel > 2.0 * length(rear - surface) + 2.0)
        return vec4(0.0);
    vec4 clip = gbufferProjection * (gbufferModelView * vec4(surface + dir * travel, 1.0));
    if (clip.w <= 0.0) return vec4(0.0);
    vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
#ifdef TAA
    uv += 0.5 * djlitter;
#endif
    if (any(lessThan(uv, vec2(0))) || any(greaterThanEqual(uv, vec2(1)))) return vec4(0.0);
    ivec2 px = ivec2(uv * vec2(viewWidth, viewHeight));
    vec4 candidate = texelFetch(colortex15, px, 0);
    if (candidate.a <= 0.0 || dot(candidate.xyz - surface, axis) <= 0.0)
        return vec4(0.0);
    if (intoWater && texelFetch(colortex8, px, 0).b <= 0.5) return vec4(0.0);
    return vec4(uv, travel, 1.0);
}
#endif

#if GF_REFRACTION_TYPE == 2
// Distort a screen UV by the projected separation of incident and refracted
// rays evaluated on the SAME view-depth plane. One estimate, no ray march.
// Anchoring the offset to texcoord preserves the current TAA jitter and makes
// an unchanged direction exactly identity, even with half-float positions.
bool gfScreenRefractionPixel(vec3 surface, vec3 incidentDir, vec3 refractedDir,
                             vec3 rear, out ivec2 p)
{
    p = ivec2(0);
    if (dot(refractedDir, refractedDir) <= 0.25) return false;
    vec3 viewStart = (gbufferModelView * vec4(surface, 1.0)).xyz;
    vec3 viewRear = (gbufferModelView * vec4(rear, 1.0)).xyz;
    vec3 incidentView = mat3(gbufferModelView) * incidentDir;
    vec3 refractedView = mat3(gbufferModelView) * refractedDir;
    float deltaZ = viewRear.z - viewStart.z;
    if (deltaZ >= -1e-5 || incidentView.z >= -1e-5 ||
        refractedView.z >= -1e-5) return false;

    float ti = deltaZ / incidentView.z;
    float tr = deltaZ / refractedView.z;
    vec3 deltaView = refractedView * tr - incidentView * ti;
    // Both endpoints have the same view Z and hence the same perspective W.
    deltaView.z = 0.0;
    float clipW = gbufferProjection[2][3] * viewRear.z + gbufferProjection[3][3];
    if (clipW <= 1e-5) return false;
    vec2 offset = (gbufferProjection * vec4(deltaView, 0.0)).xy * (0.5 / clipW);
    vec2 uv = texcoord + offset;
    // Reject off-screen rays instead of stretching the edge texel.
    if (any(isnan(uv)) || any(isinf(uv)) ||
        any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0))))
        return false;
    p = ivec2(uv * vec2(textureSize(colortex15, 0)));
    return true;
}

bool gfSampleScreenRefraction(vec3 surface, vec3 incidentDir, vec3 dir,
                              vec3 interfaceNormal, vec3 rear, bool intoWater,
                              out ivec2 hitPixel, out vec3 hitPosition)
{
    hitPixel = ivec2(0);
    hitPosition = vec3(0.0);
    ivec2 p;
    if (!gfScreenRefractionPixel(surface, incidentDir, dir, rear, p)) return false;
    if (gfWaterRefractionSky(p)) return false;
    vec4 candidate = texelFetch(colortex15, p, 0);
    // The sampled geometry must be on the transmitted side, not a foreground
    // occluder. Keep the original underwater-material validation.
    if (candidate.a <= 0.0 ||
        (intoWater && texelFetch(colortex8, p, 0).b <= 0.5) ||
        dot(candidate.xyz - surface, interfaceNormal) > 0.03 ||
        dot(candidate.xyz - surface, dir) <= 0.005)
        return false;
    hitPixel = p;
    hitPosition = candidate.xyz;
    return true;
}
#endif

bool gfReadAirRefractionHit(vec4 hit, vec3 surface, vec3 dir, vec3 interfaceNormal, out vec3 result)
{
    result = vec3(0.0);
    if (hit.w <= 0.5 || any(lessThan(hit.xy, vec2(0.0))) ||
        any(greaterThanEqual(hit.xy, vec2(1.0)))) return false;
    ivec2 p = ivec2(hit.xy * vec2(textureSize(colortex15, 0)));
    if (gfWaterRefractionSky(p)) return false;
    vec4 rearSample = texelFetch(colortex15, p, 0);
    if (rearSample.a <= 0.0 || dot(rearSample.xyz - surface, interfaceNormal) > 0.03 ||
        dot(rearSample.xyz - surface, dir) <= 0.005) return false;
    float skylight = texelFetch(colortex1, p, 0).g;
    result = groundFog(gfSceneHdrFetch(colortex0, p, 0).rgb, surface, rearSample.xyz,
                       skylight * skylight);
    return true;
}

vec3 gfTraceIntoAir(vec3 surface, vec3 dir, vec3 rear, vec3 interfaceNormal, bool backSky, bool showSun, out bool visibleSun)
{
    visibleSun = false;
#if GF_REFRACTION_TYPE == 1
    if (!backSky) {
        vec4 hit = gfAnalyticHit(surface, dir, rear, interfaceNormal, false);
        vec3 result;
        if (gfReadAirRefractionHit(hit, surface, dir, interfaceNormal, result)) return result;
    }
#elif GF_REFRACTION_TYPE == 0
    vec4 hit = gfTraceScene(surface, dir, 392.0, 0.12);
    vec3 result;
    if (gfReadAirRefractionHit(hit, surface, dir, interfaceNormal, result)) return result;
#endif
    // Only an unobstructed, refracted air ray can expose the sun disc.
    return gfShellExitSky(surface, dir, interfaceNormal, showSun, visibleSun);
}

#endif

void gfSceneColorMain()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    // colortex0 contains the opaque lighting result. Reuse per-pixel results locally.
    vec4 materialFlags = texelFetch(colortex8, pixel, 0);
    GfSceneLayers layers = gfSceneLayers(pixel, texcoord);
    if (layers.front >= 1.0) discard;
    bool backSky = layers.rear >= 1.0;
#if GF_WATER_RENDER_TYPE == 0
    bool special = gfNeedsTransparentPass(layers, materialFlags, isEyeInWater);
#else
    bool special = gfNeedsTransparentPass(layers, materialFlags, 0);
#endif
    if (!special) discard;
    vec3 translucentAlphaColor;
    vec3 sceneColor = gfComposeTranslucentBeforeFog(
        materialFlags, gfSceneHdrFetch(colortex0, pixel, 0), pixel, backSky, translucentAlphaColor);
    float opaqueLight = gfOpaqueSkyLight(pixel);
    gfMarkReflection(materialFlags);
    bool hasTransparentLayer = layers.translucent;
    float camera_r = gfCameraRadius;
    // The front MRT stores zero alpha on every non-translucent pixel.
    vec3 pixel_world_pos0 = hasTransparentLayer ? gfFrontPosition(pixel)
                                               : texelFetch(colortex15, pixel, 0).xyz;
    if (hasTransparentLayer && gfIsIceMaterial(materialFlags)) {
        // Neutral straight-through transmission; compose the eye leg after Fresnel.
        vec3 ray = normalize(pixel_world_pos0);
        vec3 transmitted = sceneColor;
        if (backSky) {
            vec3 base = sky(texcoord, 1.0, camera_r).rgb;
            vec4 planet = renderEarth(pixel_world_pos0, ray);
            if (planet.a > 0.5) base = planet.rgb;
            vec3 fogT, fogS;
            gfSkyFogTransport(pixel_world_pos0, ray, fogT, fogS);
            transmitted = gfSkyAirSegment(pixel_world_pos0, pixel_world_pos0 + ray, base, 1.0, 64, fogT) + fogS;
        } else {
            vec3 rear = texelFetch(colortex15, pixel, 0).xyz;
            transmitted = groundFog(sceneColor, pixel_world_pos0, rear, opaqueLight);
        }
        finalcolor = vec4(transmitted, 1.0);
        return;
    }
#if GF_WATER_RENDER_TYPE == 0
    // Above-water transmission to a missing opaque background. Resolve this
    // before the generic translucent/sky branches, including DH water LODs.
    // Do not read colortex0 at a refracted sky coordinate.
    if (isEyeInWater == 0 && materialFlags.b > 0.5) {
        if (backSky) {
            vec3 ray = normalize(pixel_world_pos0);
#ifdef GF_WATER_REFRACTION
            vec3 normal = normalize(texelFetch(colortex5, pixel, 0).xyz * 2.0 - 1.0);
            if (dot(normal, ray) > 0.0) normal = -normal;
            normal = grafunWaterNormal(normal, pixel_world_pos0);
            ray = refract(ray, normal, gfAirWaterEta);
#endif
            finalcolor = vec4(gfShellWaterOnly(pixel_world_pos0, ray), 1.0);
#ifdef DEBUG_WATER_SHELL_PATH
            finalcolor.a = 3.0;
#endif
            return;
        }
    }

    // Underwater opaque hits have no air segment. For a visible water
    // interface, apply the eye segment after reflection in composite6.
    if (isEyeInWater == 1 && !hasTransparentLayer) {
#if defined(GF_SEPARATE_REFLECTION_FOG)
        // Alpha 2 marks unfogged underwater opaque radiance until composite6.
        finalcolor = vec4(sceneColor, 2.0);
#else
#ifdef GF_HALF_RES_WATER_FOG
        vec3 waterFogTransmittance, waterFogScatter;
        if (gfReadHalfResolutionWaterFog(pixel, false, pixel_world_pos0,
                                         waterFogTransmittance, waterFogScatter)) {
            finalcolor = vec4(sceneColor * waterFogTransmittance + waterFogScatter, 1.0);
            return;
        }
#endif
        finalcolor = vec4(gfWaterFog(sceneColor, vec3(0.0), pixel_world_pos0, false), 1.0);
#endif
        return;
    }

#endif
const int ATMOSPHERE_STEPS = 64;
vec3 result = sceneColor;
bool isWater = materialFlags.b > 0.5;

// composite1 keeps the rear position even when water covers this pixel.
if (hasTransparentLayer)
{
    vec3 pixel_world_pos1 = texelFetch(colortex15, pixel, 0).xyz;
    if (isWater)
{
#if GF_WATER_RENDER_TYPE == 0
    // Depth pairs approximate the water path along the unrefracted ray.
    vec3 rayDirection = pixel_world_pos0;
    if (dot(rayDirection, rayDirection) <= 1e-8)
        rayDirection = pixel_world_pos1;
    if (dot(rayDirection, rayDirection) <= 1e-8)
        rayDirection = vec3(0.0, 1.0, 0.0);
    rayDirection = normalize(rayDirection);

    if (isEyeInWater == 1) {
        bool visibleSun = false;
        vec3 interfaceNormal = normalize(texelFetch(colortex5, pixel, 0).xyz * 2.0 - 1.0);
        if (dot(interfaceNormal, rayDirection) > 0.0) interfaceNormal = -interfaceNormal;
#ifdef GF_DUAL_WATER_SHADOW
        // Select the disc before waves can bend the ray or trigger TIR.
        vec3 flatAir = gfFlatWaterAirRay(rayDirection);
        bool showSun = sun_world.y > 0.0 && gfInsideSunDisc(flatAir);
#endif
#ifndef GF_WATER_REFRACTION
        vec3 straight = sceneColor;
        if (backSky) {
            vec3 skyDir = rayDirection;
#ifdef GF_DUAL_WATER_SHADOW
            if (showSun) skyDir = normalize(flatAir);
#else
            bool showSun = gfInsideSunDisc(rayDirection);
#endif
            straight = gfShellExitSky(pixel_world_pos0, skyDir, interfaceNormal, showSun, visibleSun);
        } else {
            straight = groundFog(straight, pixel_world_pos0, pixel_world_pos1, opaqueLight);
        }
        finalcolor = vec4(straight, 1.0);
#else
        vec3 airDir;
#ifdef GF_DUAL_WATER_SHADOW
        if (showSun) {
            airDir = flatAir;
        } else
#else
        bool showSun = false;
#endif
        {
            interfaceNormal = grafunWaterNormal(interfaceNormal, pixel_world_pos0);
            airDir = refract(rayDirection, interfaceNormal, 1.0 / gfAirWaterEta);
        }
#ifndef GF_DUAL_WATER_SHADOW
        // Snell's law applies to the sky and solar disc as well as objects.
        // Never expose a solar disc using the original incident view direction.
        if (dot(airDir, airDir) > 0.5) showSun = gfInsideSunDisc(normalize(airDir));
#endif
        vec3 transmitted = vec3(0.0);
#if GF_REFRACTION_TYPE == 2
        if (dot(airDir, airDir) > 0.5) {
            vec3 skyDir = normalize(airDir);
            ivec2 samplePixel;
            vec3 samplePosition;
            bool valid = !backSky && gfSampleScreenRefraction(
                pixel_world_pos0, rayDirection, skyDir, interfaceNormal,
                pixel_world_pos1, false, samplePixel, samplePosition);
            if (valid) {
                vec3 sampleColor = gfSceneHdrFetch(colortex0, samplePixel, 0).rgb;
                float sampleLight = texelFetch(colortex1, samplePixel, 0).g;
                transmitted = groundFog(sampleColor, pixel_world_pos0,
                                        samplePosition, sampleLight * sampleLight);
            } else {
                transmitted = gfShellExitSky(pixel_world_pos0, skyDir, interfaceNormal,
                                              gfInsideSunDisc(skyDir), visibleSun);
            }
        } else
#endif
        if (dot(airDir, airDir) > 0.5)
            transmitted = gfTraceIntoAir(pixel_world_pos0, normalize(airDir), pixel_world_pos1, interfaceNormal,
                                         backSky, showSun, visibleSun);
        finalcolor = vec4(transmitted, 1.0);
#endif
#ifdef Sun_Bloom
        // Tag only an unobstructed solar disc. Alpha 1/2 keeps its fog meaning.
        if (visibleSun) finalcolor.a = -1.0;
#endif
        return;
    }

#ifndef GF_WATER_REFRACTION
    // Rear depth is absent in both native and DH buffers. Fog only.
    if (backSky)
        result = gfShellWaterOnly(pixel_world_pos0, rayDirection);
    else
        result = gfWaterFog(sceneColor, pixel_world_pos0, pixel_world_pos1, true);
#else
    vec3 n = textureLod(colortex5, texcoord, 0.0).xyz * 2.0 - 1.0;
    if (dot(n, rayDirection) > 0.0) n = -n;
    n = grafunWaterNormal(normalize(n), pixel_world_pos0);
    vec3 transmitted = refract(rayDirection, n, gfAirWaterEta);
    float waterLength = length(pixel_world_pos1) - length(pixel_world_pos0);
    bool found = false;
    if (!backSky && waterLength > 1e-5) {
#if GF_REFRACTION_TYPE == 2
        ivec2 rearPixel;
        vec3 rearPosition;
        found = gfSampleScreenRefraction(pixel_world_pos0, rayDirection, transmitted,
                                         n, pixel_world_pos1, true, rearPixel, rearPosition);
        if (found)
            result = gfWaterFog(gfSceneHdrFetch(colortex0, rearPixel, 0).rgb,
                                pixel_world_pos0, rearPosition, true);
#else
#if GF_REFRACTION_TYPE == 1
        vec4 hit = gfAnalyticHit(pixel_world_pos0, transmitted, pixel_world_pos1, n, true);
#else
        float reach = max(waterLength, min(120.0, waterLength * 1.6 + 2.0));
        vec4 hit = gfTraceScene(pixel_world_pos0, transmitted, reach, 0.15);
#endif
        if (hit.w > 0.5 && all(greaterThanEqual(hit.xy, vec2(0.0))) &&
            all(lessThan(hit.xy, vec2(1.0)))) {
            ivec2 rearPixel = ivec2(hit.xy * vec2(textureSize(colortex15, 0)));
            // An analytic or traced result is still a sky miss if both
            // opaque depth buffers are empty. Do not sample color first.
            if (!gfWaterRefractionSky(rearPixel) &&
                texelFetch(colortex8, rearPixel, 0).b > 0.5) {
                vec4 rearSample = texelFetch(colortex15, rearPixel, 0);
                found = rearSample.a > 0.0
                     && dot(rearSample.xyz - pixel_world_pos0, n) <= 0.03
                     && dot(rearSample.xyz - pixel_world_pos0, transmitted) > 0.005;
                if (found)
                    result = gfWaterFog(gfSceneHdrFetch(colortex0, rearPixel, 0).rgb,
                                        pixel_world_pos0, pixel_world_pos0 + transmitted * hit.z, true);
            }
        }
#endif
    }
    // No rear geometry or invalid screen hit: replace the whole transmission leg.
    // Any refraction miss uses the same direction-dependent shell integral.
    // The old constant deep-water cache remains available for SSR only.
    if (!found) {
        result = gfShellWaterOnly(pixel_world_pos0, transmitted);
#ifdef DEBUG_WATER_SHELL_PATH
        finalcolor = vec4(result, 3.0);
        return;
#endif
    }
#endif
#else
        // Straight alpha over the unbent scene, including sky seen from below.
        vec3 background = sceneColor;
        if (backSky) {
            vec3 dir = normalize(pixel_world_pos0);
            background = sky(texcoord, 1.0, camera_r).rgb;
            vec4 planet = renderEarth(vec3(0.0), dir);
            if (planet.a > 0.5) background = planet.rgb;
            background = gfSkyAirSegment(vec3(0.0), dir, background, 1.0, ATMOSPHERE_STEPS);
        }
        result = mix(background, gfHdrFetch(colortex12, pixel, 0).rgb, materialFlags.r);
        if (!backSky)
            result = groundFog(result, vec3(0.0), pixel_world_pos0, opaqueLight);
#endif
    }
    else
    {
    // Translucent layer was already blended above, before fog.
    // Keep its known color instead of accumulating into undefined 'result'.
    result = sceneColor;
    // 第一段：相机 -> 前景半透明物体。
    // 非天空路径由独立 groundFog() 处理。


    // 第二段：半透明物体 -> 后方物体或天空
    vec3 backDirection = pixel_world_pos1 - pixel_world_pos0;

    if (backSky)
    {
        backDirection = pixel_world_pos1;

        if (dot(backDirection, backDirection) <= 1e-8)
            backDirection = pixel_world_pos0;
    }

    if (dot(backDirection, backDirection) > 1e-8)
    {
        backDirection = normalize(backDirection);

        // Behind the translucent layer, independently shade the Earth.
        // Only use the main-pass sky color when the globe is not in the way.
        vec3 backColor = backSky
            ? sky(texcoord, 1.0, camera_r).rgb
            : sceneColor;
        if (backSky)
        {
            vec4 backPlanet = renderEarth(pixel_world_pos0, backDirection);
            if (backPlanet.a > 0.5)
                backColor = backPlanet.rgb;
        }

        vec3 backSegmentColor;
        if (backSky)
        {
            // A sky segment keeps the original atmosphere renderer.
            backSegmentColor = gfSkyAirSegment(
                pixel_world_pos0,
                pixel_world_pos0 + backDirection,
                backColor,
                1.0,
                ATMOSPHERE_STEPS
            );
        }
        else
        {
            backSegmentColor = groundFog(
                backColor,
                pixel_world_pos0,
                pixel_world_pos1,
                opaqueLight
            );
        }

        // Add only the atmospheric change. Without fog this is exactly zero,
        // so the existing translucent color is not counted twice.
        result += (backSegmentColor - backColor) * translucentAlphaColor;
    }
    }
}
finalcolor = vec4(result, 1.0);
}

// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    finalcolor.rgb = gfSceneHdrEncode(finalcolor.rgb);
    gfSceneAlphaOut = vec4(finalcolor.a, 0.0, 0.0, finalcolor.a);
}

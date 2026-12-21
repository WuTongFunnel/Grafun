
#version 450 compatibility
#define GF_READ_OCEAN_VIEW
#include "/lib/function.glsl"
#include "/lib/12_cloud.glsl"
#include "/lib/scene_positions.glsl"
#include "/lib/16_ground_fog.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/13_water_surface.glsl"
#if defined(GF_WATER_REFRACTION) && !defined(GF_ANALYTIC_REFRACTION)
#define GF_TRACE_OPAQUE
#include "/lib/scene_trace.glsl"
#endif
#include "/lib/water_fog.glsl"
#endif

in vec2 texcoord;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 finalcolor;

vec3 gfSkyAirSegment(vec3 origin, vec3 target, vec3 color, float depth, int steps)
{
    vec3 direction = normalize(target - origin);
    vec3 airOrigin = gfAirSamplePosition(origin);
    target += airOrigin - origin;
    origin = airOrigin;
    vec3 skyColor;
#ifdef SKY_VIEW_LUT
    vec3 scattering = gfSampleSkyViewScattering(direction);
    vec3 transmittance = onlyafterT(origin, direction);
    skyColor = scattering + color * transmittance;
#else
    skyColor = atmosphere(origin, target, color, depth, steps);
#ifdef AIRGLOW
    skyColor += airglow(origin, direction);
#endif
#endif
    skyColor = gfCloudSky(origin, direction, skyColor, false);
    return gfSkyLocalFog(skyColor, origin, direction);
}

// Merge former composite3 into the same per-pixel execution as composite4.
// Exactly the original composition formulas and ordering.
vec3 gfComposeTranslucentBeforeFog(vec4 materialFlags, vec4 color)
{
    if (materialFlags.b > 0.5)
        return color.rgb;

    if (materialFlags.g > 0.5)
    {
        vec3 reflection = texture(colortex9, texcoord).rgb;
        return 0.5 * reflection + 0.48 * color.rgb;
    }
#ifdef DISTANT_HORIZONS
    if (gfDhOpaqueSky(texcoord))
#else
    if (texture(depthtex1, texcoord).r == 1.0)
#endif
        return color.rgb;

    vec3 alphaColor = pow(texture(colortex3, texcoord).rgb, vec3(2.2));
    vec3 reflection = texture(colortex9, texcoord).rgb;
    return alphaColor * color.rgb + reflection * materialFlags.r;
}

#ifdef GF_WATER_REFRACTION
#ifdef GF_ANALYTIC_REFRACTION
// One plane intersection and one projection. Use a local horizontal bed
// below water and a view-facing background plane above the interface.
vec4 gfAnalyticHit(vec3 surface, vec3 dir, vec3 rear, bool intoWater)
{
    vec3 axis = intoWater ? -gfLocalUp(surface) : normalize(surface);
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
    ivec2 px = ivec2(uv * vec2(textureSize(colortex15, 0)));
    vec4 candidate = texelFetch(colortex15, px, 0);
    if (candidate.a <= 0.0 || dot(candidate.xyz - surface, axis) <= 0.0)
        return vec4(0.0);
    if (intoWater && texelFetch(colortex8, px, 0).b <= 0.5) return vec4(0.0);
    return vec4(uv, travel, 1.0);
}
#endif

vec3 gfTraceIntoAir(vec3 surface, vec3 dir, vec3 rear, bool backSky, bool showSun, out bool visibleSun)
{
    visibleSun = false;
#ifdef GF_ANALYTIC_REFRACTION
    if (!backSky) {
        vec4 hit = gfAnalyticHit(surface, dir, rear, false);
        vec2 uv = hit.w > 0.5 ? hit.xy : texcoord;
        vec3 endpoint = hit.w > 0.5 ? surface + dir * hit.z : rear;
        float skylight = textureLod(colortex1, uv, 0.0).g;
        return groundFog(textureLod(colortex0, uv, 0.0).rgb, surface, endpoint, skylight * skylight);
    }
#else
    vec4 hit = gfTraceScene(surface, dir, 392.0, 0.12, 256);
    if (hit.w > 0.5) {
        vec3 color = textureLod(colortex0, hit.xy, 0.0).rgb;
        float skylight = textureLod(colortex1, hit.xy, 0.0).g;
        return groundFog(color, surface, surface + dir * hit.z, skylight * skylight);
    }
#endif
    // Only a sky miss can expose the disc selected by the flat interface.
    // Do not test the wave-refracted sky ray for another copy of the sun.
    visibleSun = showSun;
    vec3 skyColor = gfSkyBackgroundDisc(dir, vec2(0.0), 1.0, 0.0, showSun).rgb;
    vec4 planet = renderEarth(surface, dir);
    if (planet.a > 0.5 && !showSun) skyColor = planet.rgb;
    return gfSkyAirSegment(surface, surface + dir, skyColor, 1.0, 64);
}

#endif

void main()
{
    // colortex0 is the pre-composite3 color. Reuse per-pixel results locally.
    vec4 materialFlags = texture(colortex8, texcoord);
    vec3 sceneColor = gfComposeTranslucentBeforeFog(
        materialFlags, texture(colortex0, texcoord));

    float depth0 = texture(depthtex0, texcoord).r;
    float depth1 = texture(depthtex1, texcoord).r;

    float camera_r = gfCameraRadius;

    bool frontSky = depth0 >= 0.999999;
    bool backSky = depth1 >= 0.999999;
    bool hasTransparentLayer = depth0 != depth1;

    // Only local fog uses the skylight intensity.
    float opaqueLight = 0.0;
#if GF_GROUND_FOG_ENABLED != 0
    opaqueLight = pow(texture(colortex1, texcoord).g, 2.0);
#endif

#ifdef DISTANT_HORIZONS


    bool dhTranslucent = gfDhHasTranslucent(texcoord);

    frontSky = gfDhFrontSky(texcoord);
    // Rear-sky depth is needed only for translucent rays.
    hasTransparentLayer = dhTranslucent;

#endif

    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec3 pixel_world_pos0 = gfFrontPosition(pixel);

#if GF_WATER_RENDER_TYPE == 0
    // Underwater opaque hits have no air segment. For a visible water
    // interface, apply the eye segment after reflection in composite6.
    if (isEyeInWater == 1 && !frontSky && !hasTransparentLayer) {
#if defined(GF_SEPARATE_REFLECTION_FOG)
        // Alpha 2 marks unfogged underwater opaque radiance until composite6.
        finalcolor = vec4(sceneColor, 2.0);
#else
        finalcolor = vec4(gfWaterFog(sceneColor, vec3(0.0), pixel_world_pos0, false), 1.0);
#endif
        return;
    }

#endif
const int ATMOSPHERE_STEPS = 64;

// The sky is generated ONLY here (not inside atmosphere()).
// Independently rendered Earth overwrites background stars on a hit.
if (frontSky)
{
    sceneColor += sky(texcoord, 1.0, camera_r).rgb;

    vec4 planet = renderEarth(vec3(0.0), pixel_world_pos0);
    if (planet.a > 0.5)
        sceneColor = planet.rgb;
}

vec3 result;
bool isWater = materialFlags.b > 0.5;

// composite1 keeps the rear position even when water covers this pixel.
if (hasTransparentLayer && !frontSky)
{
    vec3 pixel_world_pos1 = texelFetch(colortex15, pixel, 0).xyz;
#ifdef DISTANT_HORIZONS
    backSky = gfDhOpaqueSky(texcoord);
#endif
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
            visibleSun = showSun;
            straight = gfSkyBackgroundDisc(skyDir, texcoord, 1.0, 0.0, showSun).rgb;
            vec4 planet = renderEarth(pixel_world_pos0, skyDir);
            if (planet.a > 0.5 && !showSun) straight = planet.rgb;
            straight = gfSkyAirSegment(pixel_world_pos0, pixel_world_pos0 + skyDir,
                                  straight, 1.0, ATMOSPHERE_STEPS);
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
        const bool showSun = false;
#endif
        {
            vec3 normal = textureLod(colortex5, texcoord, 0.0).xyz * 2.0 - 1.0;
            if (dot(normal, rayDirection) > 0.0) normal = -normal;
            normal = grafunWaterNormal(normal, pixel_world_pos0);
            airDir = refract(rayDirection, normal, 1.0 / gfAirWaterEta);
        }
        vec3 transmitted = vec3(0.0);
#ifndef GF_DUAL_WATER_SHADOW
        if (backSky && gfInsideSunDisc(rayDirection)) {
            visibleSun = true;
            vec3 sun = skybackground(rayDirection, texcoord, 1.0, 0.0).rgb;
            transmitted = gfSkyAirSegment(pixel_world_pos0, pixel_world_pos0 + rayDirection,
                                     sun, 1.0, ATMOSPHERE_STEPS);
        } else
#endif
        if (dot(airDir, airDir) > 0.5)
            transmitted = gfTraceIntoAir(pixel_world_pos0, normalize(airDir), pixel_world_pos1,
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
    vec3 backgroundColor = backSky
        ? sky(texcoord, 1.0, camera_r).rgb
        : sceneColor;

    if (backSky)
    {
        // Keep the independently shaded planet in front of distant stars.
        vec4 backPlanet = renderEarth(vec3(0.0), rayDirection);
        if (backPlanet.a > 0.5)
            backgroundColor = backPlanet.rgb;
    }

    if (backSky)
    {
        // Start sky scattering at the interface to avoid counting the air leg twice.
        result = gfSkyAirSegment(
            pixel_world_pos0,
            pixel_world_pos0 + rayDirection,
            backgroundColor,
            1.0,
            ATMOSPHERE_STEPS
        );
    }
    else
        result = gfWaterFog(backgroundColor, pixel_world_pos0, pixel_world_pos1, true);
#else
    vec3 n = textureLod(colortex5, texcoord, 0.0).xyz * 2.0 - 1.0;
    if (dot(n, rayDirection) > 0.0) n = -n;
    n = grafunWaterNormal(normalize(n), pixel_world_pos0);
    vec3 transmitted = refract(rayDirection, n, gfAirWaterEta);
    float waterLength = length(pixel_world_pos1) - length(pixel_world_pos0);
    bool found = false;
    if (!backSky && waterLength > 1e-5) {
#ifdef GF_ANALYTIC_REFRACTION
        vec4 hit = gfAnalyticHit(pixel_world_pos0, transmitted, pixel_world_pos1, true);
#else
        float reach = max(waterLength, min(120.0, waterLength * 1.6 + 2.0));
        vec4 hit = gfTraceScene(pixel_world_pos0, transmitted, reach, 0.15, 256);
#endif
        found = hit.w > 0.5 && textureLod(colortex8, hit.xy, 0.0).b > 0.5;
        if (found)
            result = gfWaterFog(textureLod(colortex0, hit.xy, 0.0).rgb, pixel_world_pos0,
                                pixel_world_pos0 + transmitted * hit.z, true);
    }
    // No rear geometry or invalid screen hit: replace the whole transmission leg.
    if (!found) result = gfDeepWaterFallback(pixel_world_pos0, transmitted);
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
        result = mix(background, texture(colortex9, texcoord).rgb, materialFlags.r);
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
        vec3 alpha_color = pow(texture(colortex3, texcoord).rgb, vec3(2.2));
        result += (backSegmentColor - backColor) * alpha_color;
    }
    }
}
else
{
    // 没有半透明层：直接计算相机到目标的整段

    if (frontSky)
    {
#ifdef SKY_VIEW_LUT
        vec3 rayDirection = normalize(pixel_world_pos0);
        vec3 skyViewScattering = gfSampleSkyViewScattering(rayDirection);

        // If the view hits the solid Earth, attenuate only the camera-to-ground
        // segment; never sample atmospheric transmittance through the planet.
        vec3 backgroundT = onlyafterT(vec3(0.0), rayDirection);
        vec2 groundHit = intersectGround(vec3(0.0), rayDirection);
        if (groundHit.x >= 0.0 && groundHit.y >= 0.0)
        {
            vec3 nearPoint = rayDirection * groundHit.x;
            // Keep the LUT lookup just above the surface to avoid float rounding
            // placing the exact sphere intersection below MC_r.
            // Reverse-ray transmittances isolate the finite camera-ground path.
            vec3 surfaceT = onlyafterT(nearPoint, rayDirection);
            backgroundT = clamp(backgroundT / surfaceT,
                                vec3(0.0), vec3(1.0));
        }

        result = skyViewScattering + sceneColor * backgroundT;
#else
        // Without SkyViewLUT, sky pixels still use the original atmosphere.
        result = atmosphere(
            vec3(0.0),
            pixel_world_pos0,
            sceneColor,
            1.0,
            ATMOSPHERE_STEPS
        );
#ifdef AIRGLOW
        result += airglow(vec3(0.0), normalize(pixel_world_pos0));
#endif
#endif
    }
    else
    {
        // All non-sky scene segments use the independent ground-fog renderer.
        result = groundFog(
            sceneColor,
            vec3(0.0),
            pixel_world_pos0,
            opaqueLight
        );
    }
}

finalcolor = vec4(result, 1.0);

    if (frontSky)
        finalcolor.rgb = gfCloudSky(vec3(0.0), normalize(pixel_world_pos0), finalcolor.rgb, false);
    if (frontSky)
        finalcolor.rgb = gfSkyLocalFog(finalcolor.rgb, vec3(0.0), normalize(pixel_world_pos0));
}

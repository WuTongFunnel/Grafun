#version 450 compatibility
#define GF_FULLSCREEN_JITTER 1
#define GF_READ_OCEAN_VIEW
#define GF_READ_GROUND_FOG_VIEW
#include "/lib/function.glsl"
#include "/lib/12_cloud.glsl"
#include "/lib/scene_positions.glsl"
#include "/lib/16_ground_fog.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/13_water_surface.glsl"
#include "/lib/water_fog.glsl"
#endif

#ifdef GF_VOXEL_RT
#include "/lib/voxel_trace.glsl"
#endif
uniform sampler3D atom;
in vec2 texcoord;

/* RENDERTARGETS: 12 */
layout(location = 0) out vec4 finalcolor;

#ifdef GRAFUN_REFLECTIONS
#include "/lib/scene_trace.glsl"
#include "/lib/ssr_demand.glsl"

// Screen-space reflections with optional Hi-Z acceleration
// Coordinate conventions:
//   worldPos: camera-relative WORLD coordinates
//   rayVS: camera/view coordinates (forward = negative Z)
//   P0/P1: screen PIXELS; DDA visits each crossed pixel cell
//   k=1/clip.w, Q=viewPos*k -> perspective-correct interpolation
// =============================================================
vec4 grafunSSR(vec3 worldPos, vec3 normal, vec3 reflectionDir, bool waterSurface)
{
    // The old SSR_STEP_SIZE now determines WORLD RAY REACH, not pixel stride.
    float maxDistance = max(SSR_STEP_SIZE, 0.001) * float(SSR_MAX_STEPS);
    float thickness = max(SSR_THICKNESS, 0.001);
    vec2 resolution = vec2(viewWidth, viewHeight);

    // Reject rays going into the solid surface.
    if (dot(reflectionDir, normal) <= 1e-5)
        return vec4(0.0);

    // Offset the start to prevent immediate self-reflection.
    float startBias = clamp(thickness * 0.15, 0.03, 0.15);
    vec3 originWS = worldPos + normal * startBias
                              + reflectionDir * 0.04;

    vec4 hit = gfTraceScene(originWS, reflectionDir, maxDistance, thickness);
    if (hit.w == 0.0) return vec4(0.0);
    ivec2 px = ivec2(hit.xy * resolution);
#if GF_WATER_RENDER_TYPE == 0
    // Reflection stays in the incident-side hemisphere of the actual
    // interface, not necessarily above/below a horizontal sea plane.
    if (waterSurface) {
        vec3 hitPosition = gfFrontPosition(px);
        vec3 displacement = hitPosition - worldPos;
        if (dot(displacement, normal) < -0.03 ||
            dot(displacement, reflectionDir) <= 0.005 ||
            (isEyeInWater == 1 && texelFetch(colortex8, px, 0).b > 0.5))
            return vec4(0.0);
    }
#endif
    vec4 source = vec4(gfSceneHdrFetch(colortex0, px, 0).rgb, texelFetch(colortex9, px, 0).r);
#if defined(GF_SEPARATE_REFLECTION_FOG)
    if (isEyeInWater == 1 && source.a > 1.5) {
        vec3 receiver = texelFetch(colortex15, px, 0).xyz;
        // Integrate from the reflecting interface toward the hit. The
        // camera leg is applied after the Fresnel blend in composite6.
        if (waterSurface)
            source.rgb = gfMarchWaterView(source.rgb, worldPos, receiver, true, false, true, false);
        else
            source.rgb = gfWaterFog(source.rgb, vec3(0.0), receiver, false);
    }
#endif
    return vec4(source.rgb, 1.0);
}

void gfReflectionMain()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    // This is a reflection-only target, NOT a copy of the scene color.
    // Background pixels must not leak into the SSR blur.
    finalcolor = vec4(0.0);

    vec4 materialFlags = texelFetch(colortex8, pixel, 0);
    float alpha_g = materialFlags.g;
    float alpha_r = materialFlags.r;
    bool isWater = materialFlags.b > 0.5;
    bool isIce = gfIsIceMaterial(materialFlags);
    if (!gfReflectionMaterialEligible(materialFlags, wetness)) return;

#ifdef DISTANT_HORIZONS
    if (gfDhFrontSky(texcoord)) return;
#else
    if (texelFetch(depthtex0, pixel, 0).r >= 1.0) return;
#endif



    vec3 worldPos = gfFrontPosition(pixel);

    vec3 encodedNormal;
    if (alpha_r < 0.001 && wetness > 0.01)
        encodedNormal = texelFetch(colortex2, pixel, 0).rgb;
    else
        encodedNormal = texelFetch(colortex5, pixel, 0).rgb;

    vec3 worldNormal = normalize((encodedNormal - 0.5) * 2.0);

#ifdef Realtime_Sky
    vec3 p = worldPos + cameraPosition;
    vec3 worldUp = vec3(0.0, 1.0, 0.0);
    vec3 pcore = normalize(p - gfEarthCenterWorld);
    vec3 tempAxis = cross(worldUp, pcore);
    float theta = acos(clamp(dot(worldUp, pcore), -1.0, 1.0));
    if (dot(tempAxis, tempAxis) > 1e-12)
        worldNormal = rotateVectorAroundAxis(
            worldNormal, normalize(tempAxis), theta);
#endif

    // normalize(worldPos) points FROM CAMERA TOWARD SURFACE.
    // This is the incident direction expected by reflect().
    if (dot(worldPos, worldPos) <= 1e-10) return;
    vec3 incidentDir = normalize(worldPos);
    if (isIce && dot(-incidentDir, worldNormal) < 0.0)
        worldNormal = -worldNormal;
#if GF_WATER_RENDER_TYPE == 0
    if (isWater)
    {
        // Two-sided surface normal: face the observer, including underwater.
        if (dot(-incidentDir, worldNormal) < 0.0) worldNormal = -worldNormal;
        // Do not force the reflection above the original global water plane:
        // the perturbed local normal defines the optical hemisphere.
        worldNormal = grafunWaterNormal(worldNormal, worldPos);
    }
#endif
    vec3 reflectDir = normalize(reflect(incidentDir, worldNormal));

    vec4 ssr = vec4(0.0);
    if (gfMaterialUsesSSR(materialFlags))
        ssr = grafunSSR(worldPos, worldNormal, reflectDir, isWater);
    bool traceVoxelReflection = false;
#if defined(GF_VOXEL_RT) && defined(GRAFUN_REFLECTIONS)
    vec4 voxel = vec4(0.0);
    // Underwater paths still use the dedicated water transport solution.
    traceVoxelReflection = ssr.a < 0.5 && dot(reflectDir, worldNormal) > 0.0;
#if GF_WATER_RENDER_TYPE == 0
    traceVoxelReflection = traceVoxelReflection && isEyeInWater == 0;
#endif
#ifdef GF_WATER_SKY_ONLY
    traceVoxelReflection = traceVoxelReflection && !isWater;
#endif
    if (traceVoxelReflection) {
        voxel = gfVoxelReflection(worldPos, worldNormal, reflectDir);
        // A fully covered hit needs neither clouds nor atmospheric integration.
        if (voxel.a >= 1.0) ssr = voxel;
    }
#endif
    vec3 reflectColor = ssr.rgb;

#if GF_WATER_RENDER_TYPE == 0
    // The eye-to-interface segment is integrated separately in composite6.
    if (ssr.a < 0.5 && isWater && isEyeInWater == 1)
    {
        reflectColor = gfDeepWaterFallback(worldPos, reflectDir);
#if defined(DEBUG_WATER_SSR_FALLBACK) && !defined(GF_WATER_SKY_ONLY)
        reflectColor = vec3(sunk, 0.0, 0.0);
#endif
    }
    else
#endif
    if (ssr.a < 0.5)
    {
        vec3 reflectedOrigin = gfAirSamplePosition(worldPos + worldNormal * 0.02);
        // A ray into the lower hemisphere can hit the spherical Earth or
        // virtual ocean. The existing earth() renderer reads gfOceanView
        // for ocean pixels; never replace a planet hit with black.
        float groundDistance = gfEarthSurfaceDistance(reflectedOrigin, reflectDir);
        bool hitsGround = groundDistance >= 0.0;
        vec3 groundPoint = reflectedOrigin + reflectDir * max(groundDistance, 0.0);

        vec3 solarRay = reflectDir;
#ifdef GF_DUAL_WATER_SHADOW
        if (!isWater && isEyeInWater == 1 && sun_world.y > 0.0) {
            GfWaterRay water;
            if (gfWaterRayAt(worldPos, gfPointReceiver(), gfWaterActiveLightDirection(), water)) {
                solarRay = gfFlatWaterAirRay(reflectDir);
            }
        }
#endif
        vec3 skyBase;
        if (hitsGround)
            skyBase = earth(groundPoint, reflectDir);
        else
            skyBase = gfSkyBackgroundDisc(
                reflectDir, vec2(0.0), 1.0, 0.0, gfInsideSunDisc(solarRay)
            ).rgb;

        vec3 fogT = vec3(1.0), fogS = vec3(0.0);
        if (!hitsGround || groundDistance > 1e-4)
            gfSkyFogTransport(reflectedOrigin, reflectDir, fogT, fogS);
        // Match the main sky's atmospheric transport, choosing finite
        // planet distance or infinite sky in the same reflected direction.
#ifdef Realtime_SkyReflection
        if (!traceVoxelReflection)
        {
            vec2 atmosphereHit = intersectEarth(reflectDir, reflectedOrigin);
            float startT = max(atmosphereHit.x, 0.0);
            float endT = hitsGround ? min(atmosphereHit.y, groundDistance) : atmosphereHit.y;
            reflectColor = skyBase;
            vec3 lowAir = vec3(0.0);
            if (endT > startT + 1e-4)
                reflectColor = Atomfog(skyBase, reflectedOrigin + reflectDir * startT,
                                       reflectedOrigin + reflectDir * endT, 8, false, lowAir);
#ifdef AIRGLOW
            if (!hitsGround) reflectColor += airglow(reflectedOrigin, reflectDir);
#endif
        }
        else
#endif
        {
            if (hitsGround && groundDistance <= 1e-4) {
                reflectColor = skyBase;
            } else {
                vec3 backgroundT = onlyafterT(reflectedOrigin, reflectDir);
                if (hitsGround) {
                    vec3 surfaceT = onlyafterT(groundPoint, reflectDir);
                    backgroundT = clamp(backgroundT / max(surfaceT, vec3(1e-12)),
                                        vec3(0.0), vec3(1.0));
                }
                reflectColor = gfSampleSkyViewScatteringClass(reflectDir, -1, vec3(1.0)) + skyBase * backgroundT;
            }
        }
        // Do not add a direct celestial disc/glint behind the opaque planet.
        if (!hitsGround) {
            float solarGlint = pow(max(dot(solarRay, sun_world), 0.0), 768.0);
            reflectColor += 0.015 * light_color * solarGlint;
            if (sunAngle > 0.5) {
                float lunarGlint = pow(max(dot(reflectDir, -sun_world), 0.0), 1024.0);
                reflectColor += 0.03 * moon_color * lunarGlint;
            }
        }
        if (!hitsGround || groundDistance > 1e-4) {
            reflectColor = gfCloudSky(reflectedOrigin, reflectDir, reflectColor, true) * fogT;
            reflectColor += fogS;
        }
    }

#if defined(GF_VOXEL_RT) && defined(GRAFUN_REFLECTIONS)
    if (voxel.a > 0.0 && voxel.a < 1.0)
        reflectColor = mix(reflectColor, voxel.rgb, voxel.a);
#endif
    float cosTheta = clamp(dot(-incidentDir, worldNormal), 0.0, 1.0);
#ifdef GF_DUAL_WATER_SHADOW
    // Give the disc the same flat Fresnel angle as its transmitted ray.
    // A wave normal can otherwise erase it near the critical angle.
    if (isWater && isEyeInWater == 1 && sun_world.y > 0.0 &&
        gfInsideSunDisc(gfFlatWaterAirRay(incidentDir)))
        cosTheta = incidentDir.y;
#endif
    float oneMinusCos = 1.0 - cosTheta;
    float fresnelSquared = oneMinusCos * oneMinusCos;
    float fresnel = fresnelSquared * fresnelSquared * oneMinusCos;
#if GF_WATER_RENDER_TYPE == 0
    if (isWater) fresnel = grafunWaterFresnel(cosTheta);
#endif
    if (isIce) {
        // Artistic full reflection; neutral transmission remains independent.
        finalcolor = vec4(reflectColor, 0.0);
        return;
    }
    // Premultiplied reflection RGB; clear dielectrics store F in alpha.
    finalcolor = vec4(fresnel * reflectColor, isWater ? fresnel : 0.0);
}
#else
void gfReflectionMain() { finalcolor = vec4(0.0); }
#endif

void main() {
    gfReflectionMain();
    finalcolor.rgb = gfHdrEncode(finalcolor.rgb);
}

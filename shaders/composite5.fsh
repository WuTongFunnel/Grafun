#version 450 compatibility
#include "/lib/function.glsl"
#include "/lib/12_cloud.glsl"
#include "/lib/scene_positions.glsl"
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

    vec4 hit = gfTraceScene(originWS, reflectionDir, maxDistance, thickness, SSR_MAX_STEPS);
    if (hit.w == 0.0) return vec4(0.0);
    ivec2 px = ivec2(hit.xy * resolution);
    vec4 source = texelFetch(colortex0, px, 0);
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

void main()
{
    // This is a reflection-only target, NOT a copy of the scene color.
    // Background pixels must not leak into the SSR blur.
    finalcolor = vec4(0.0);

    vec4 materialFlags = texture(colortex8, texcoord);
    float alpha_g = materialFlags.g;
    float alpha_r = materialFlags.r;
    bool isWater = materialFlags.b > 0.5;
#if GF_WATER_RENDER_TYPE == 1
    if (isWater) return;
#endif

#ifdef DISTANT_HORIZONS
    if (gfDhFrontSky(texcoord)) return;
#else
    if (texture(depthtex0, texcoord).r >= 0.999999) return;
#endif

    if (alpha_g > 0.5 && !isWater) return;
    // Match the translucent material threshold used by composite6.
    if (!isWater && alpha_r < 0.001 && wetness < 0.01) return;

    vec3 worldPos = gfFrontPosition(ivec2(gl_FragCoord.xy));

    vec3 encodedNormal = texture(colortex5, texcoord).rgb;
    if (alpha_r < 0.001 && wetness > 0.01)
        encodedNormal = texture(colortex2, texcoord).rgb;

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
#if GF_WATER_RENDER_TYPE == 0
    if (isWater)
    {
        // Two-sided surface normal: face the observer, including underwater.
        if (dot(-incidentDir, worldNormal) < 0.0) worldNormal = -worldNormal;
        vec3 surfaceNormal = worldNormal;
        worldNormal = grafunWaterNormal(worldNormal, worldPos);
        if (isEyeInWater == 0)
        {
#ifdef Realtime_Sky
            vec3 localUp = pcore;
#else
            vec3 localUp = vec3(0.0, 1.0, 0.0);
#endif
            if (dot(surfaceNormal, localUp) > 0.35)
            {
                // N = normalize(G + q*S). Keep reflect(I,N) above G by
                // limiting only slopes that turn the ray toward the water.
                float mu = max(dot(-incidentDir, surfaceNormal), 0.0);
                vec3 slope = worldNormal / max(dot(worldNormal, surfaceNormal), 1e-5)
                           - surfaceNormal;
                float risk = max(2.0 * dot(incidentDir, slope)
                               + mu * dot(slope, slope), 0.0);
                float limit = 0.95 * mu;
                float q = limit * inversesqrt(max(limit * limit + risk * risk, 1e-12));
                worldNormal = normalize(surfaceNormal + q * slope);
            }
        }
    }
#endif
    vec3 reflectDir = normalize(reflect(incidentDir, worldNormal));

    vec4 ssr = vec4(0.0);
#ifdef GF_WATER_SKY_ONLY
    if (!isWater)
#endif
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
        reflectColor = vec3(1000.0, 0.0, 0.0);
#endif
    }
    else
#endif
    if (ssr.a < 0.5)
    {
        vec3 reflectedOrigin = gfAirSamplePosition(worldPos + worldNormal * 0.02);
        // Test the curved horizon from the surface, including at high altitude.
        bool hitsGround = dot(reflectDir, reflectedOrigin - earth_core_position) < 0.0
                       && intersectGround(reflectedOrigin, reflectDir).y > 0.0;
        if (hitsGround)
        {
            reflectColor = vec3(0.0);
#ifdef DEBUG_WATER_SSR_FALLBACK
            if (isWater) reflectColor = vec3(1000.0, 0.0, 0.0);
#endif
        }
        else
        {
            // Screen-space miss: reflect the REAL sky, not black. Keep the
            // 8-step atmospheric reflection separate from direct-view atmosphere.
            // On a submerged reflector an off-screen sun must cross the
            // interface too. A zero exit ray (TIR) gives no solar disc or glint.
            vec3 solarRay = reflectDir;
#ifdef GF_DUAL_WATER_SHADOW
            if (!isWater && isEyeInWater == 1 && sun_world.y > 0.0) {
                GfWaterRay water;
                if (gfWaterRayAt(worldPos, gfPointReceiver(), gfWaterActiveLightDirection(), water)) {
                    solarRay = gfFlatWaterAirRay(reflectDir);
                }
            }
#endif
            vec3 skyBase = gfSkyBackgroundDisc(
                reflectDir, vec2(0.0), 1.0, 0.0, gfInsideSunDisc(solarRay)
            ).rgb;
#ifdef Realtime_SkyReflection
            // Only non-voxel reflection paths integrate from the surface.
            if (!traceVoxelReflection)
            {
                vec2 atmosphereHit = intersectEarth(reflectDir, reflectedOrigin);
                reflectColor = skyBase;
                if (atmosphereHit.y > 0.0)
                {
                    vec3 atmosphereStart = reflectedOrigin
                        + reflectDir * max(atmosphereHit.x, 0.0);
                    vec3 atmosphereEnd = reflectedOrigin + reflectDir * atmosphereHit.y;
                    reflectColor = Atomfog(skyBase, atmosphereStart, atmosphereEnd, 8);
                }
#ifdef AIRGLOW
                reflectColor += airglow(reflectedOrigin, reflectDir);
#endif
            }
            else
#endif
            {
                reflectColor = gfSampleSkyViewScattering(reflectDir)
                             + skyBase * onlyafterT(vec3(0.0), reflectDir);
            }
            // Compact specular sun/moon glints when SSR cannot hit the disc.
            float solarGlint = pow(max(dot(solarRay, normalize(sun_world)), 0.0), 768.0);
            reflectColor += 0.015 * light_color * solarGlint;
            if (sunAngle > 0.5)
            {
                float lunarGlint = pow(max(dot(reflectDir, normalize(-sun_world)), 0.0), 1024.0);
                reflectColor += 0.03 * moon_color * lunarGlint;
            }
            reflectColor = gfCloudSky(reflectedOrigin, reflectDir, reflectColor, true);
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
    float fresnel = pow(1.0 - cosTheta, 5.0);
#if GF_WATER_RENDER_TYPE == 0
    if (isWater) fresnel = grafunWaterFresnel(cosTheta);
#endif
    // Premultiplied reflection RGB; alpha stores water's F for compositing.
    finalcolor = vec4(fresnel * reflectColor, isWater ? fresnel : 0.0);
}
#else
void main() { finalcolor = vec4(0.0); }
#endif

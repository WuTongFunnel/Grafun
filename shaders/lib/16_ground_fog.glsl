#ifndef GRAFUN_GROUND_FOG_GLSL
#define GRAFUN_GROUND_FOG_GLSL

#ifndef GRAFUN_VERTEX_STAGE
#include "/lib/screen_shadow.glsl"
#include "/lib/ambient_earth.glsl"

// ============================================================
// GRAFUN GROUND FOG
// Independent from Atomfog() / SkyViewLUT.
// - Rayleigh and Mie use separate 1-T contributions.
// - Local fog varies with altitude and solar elevation at each sample.
// - Local fog optical depth uses 3-point Gauss-Legendre quadrature.
// - Weight direct visibility by each medium's density and interval length.
// - Local sky and virtual ground provide diffuse illumination.
// - Ozone is intentionally excluded from this ground-fog model.
// ============================================================

// Optical-depth budget for dropping the exponentially weak tail.
const float GF_LOCAL_FOG_TAIL_TAU = 1e-5;
const float GF_LOCAL_FOG_STEP_TAU = 1e-7;
const float GF_LOCAL_FOG_REFERENCE_SIGMA = 0.005;

// Conservative bound on the column through the tail, including grazing rays.
// For positions inside the atmosphere, radial rise along a tangent is at
// least s*s/(2*MC_ar). Its Gaussian integral bounds the omitted column.
const float GF_LOCAL_FOG_TAIL_COLUMN = GF_LOCAL_FOG_REFERENCE_SIGMA * GF_LOCAL_FOG_DENSITY
    * sqrt(2.0 * PI * MC_ar / GF_LOCAL_FOG_HEIGHT_FALLOFF);
const float GF_LOCAL_FOG_EFFECTIVE_HEIGHT = clamp(
    log(max(GF_LOCAL_FOG_TAIL_COLUMN / GF_LOCAL_FOG_TAIL_TAU, 1.0))
    / GF_LOCAL_FOG_HEIGHT_FALLOFF, 0.0, MC_atom_height);
// Cost/quality knee for half-resolution fog with temporal accumulation:
// 28 cap runs ~23% fewer shadow samples than 40 on average; the convergence
// test stays at 0.20% mean single-frame error and 0.015% TAA residual.
const int GF_GROUND_FOG_SHADOW_STEPS = 28;

// Sky/virtual ocean only: LUT mode deliberately skips local terrain shadows.
#ifdef GF_GROUND_FOG_LUT
const bool GF_SKY_LOCAL_FOG_USE_SHADOWS = false;
#else
const bool GF_SKY_LOCAL_FOG_USE_SHADOWS = true;
#endif

float gfGroundFogLocalPhase(float cosTheta)
{
    const float g = GF_LOCAL_FOG_G;
    float g2 = g * g;
    float phaseBase = 1.0 + g2 - 2.0 * g * cosTheta;
    return (1.0 / (4.0 * PI)) * (1.0 - g2) /
           (phaseBase * sqrt(phaseBase));
}

// Compare the full unshadowed fog composite with the original HDR background.
bool gfFogChangeNegligible(vec3 background, vec3 transmission, vec3 scatter)
{
    vec3 fogged = background * transmission + scatter;
    vec3 delta = abs(fogged - background);
    return all(lessThan(delta * 255.0, max(abs(background), vec3(1e-30))));
}

// Generic sphere intersection in the same camera-relative world space used
// by earth_core_position. rd must be normalized.
vec2 gfGroundFogSphereRoots(vec3 ro, vec3 rd, float radius)
{
    vec3 oc = ro - earth_core_position;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - radius * radius;
    float discriminant = b * b - c;

    if (discriminant < 0.0)
        return vec2(-1.0);

    float s = sqrt(max(discriminant, 0.0));
    return vec2(-b - s, -b + s);
}

// Sky rays vary across the planet. Surface rays share the camera solar factor.
// Physical density factors are positive, so this constant selects the sky path.
const float GF_FOG_PER_SAMPLE = -1.0;
float gfGroundFogRadialDensity(vec3 radial, float radius, vec3 sunDir, float solarFactor)
{
    float h = max(radius - MC_r, 0.0);
    if (solarFactor == GF_FOG_PER_SAMPLE)
        solarFactor = gfGroundFogSolarDensity(dot(radial, sunDir) / max(radius, 1.0));
    return GF_LOCAL_FOG_REFERENCE_SIGMA * solarFactor
         * exp(-GF_LOCAL_FOG_HEIGHT_FALLOFF * h);
}

float gfGroundFogLocalDensity(vec3 p, vec3 sunDir, float solarFactor)
{
    vec3 radial = p - earth_core_position;
    return gfGroundFogRadialDensity(radial, length(radial), sunDir, solarFactor);
}

// Integrate local fog only over the part of the ray that intersects the
// optically significant shell. Clipping first prevents a long atmosphere ray
// from missing this thin layer with its quadrature nodes.
float gfGroundFogLocalOpticalDepth(
    vec3 rayOrigin,
    vec3 rayDir,
    float pathStartT,
    float pathEndT,
    vec3 sunDir,
    float solarFactor,
    out vec2 shell
)
{
    shell = vec2(0.0);
#ifndef GF_LOCAL_FOG
    return 0.0;
#else
    if (GF_LOCAL_FOG_DENSITY == 0.0) return 0.0;
    vec2 shellHit = gfGroundFogSphereRoots(
        rayOrigin,
        rayDir,
        MC_r + GF_LOCAL_FOG_EFFECTIVE_HEIGHT
    );

    if (shellHit.y <= 0.0)
        return 0.0;

    float localStartT = max(pathStartT, max(shellHit.x, 0.0));
    float localEndT = min(pathEndT, shellHit.y);
    if (localEndT <= localStartT)
        return 0.0;

    shell = (vec2(localStartT, localEndT) - pathStartT) / (pathEndT - pathStartT);
    float localLength = localEndT - localStartT;

    // 3-point Gauss-Legendre on [0, 1].
    // Nodes: 0.1127016654, 0.5, 0.8872983346.
    // Weights: 5/18, 8/18, 5/18.
    vec3 p0 = rayOrigin + rayDir * (localStartT + localLength * 0.1127016654);
    vec3 p1 = rayOrigin + rayDir * (localStartT + localLength * 0.5);
    vec3 p2 = rayOrigin + rayDir * (localStartT + localLength * 0.8872983346);

    float d0 = gfGroundFogLocalDensity(p0, sunDir, solarFactor);
    float d1 = gfGroundFogLocalDensity(p1, sunDir, solarFactor);
    float d2 = gfGroundFogLocalDensity(p2, sunDir, solarFactor);

    return GF_LOCAL_FOG_DENSITY * localLength * (
          (5.0 / 18.0) * d0
        + (8.0 / 18.0) * d1
        + (5.0 / 18.0) * d2
    );
#endif
}

vec3 gfGroundFogAirTransmittanceToCamera(vec3 origin, vec3 dir, float distance)
{
    if (distance <= 1e-4) return vec3(1.0);
    vec4 tau = grafunSegmentTau(
        origin + dir * (0.5 * distance), dir, distance, true
    );
    return exp(-(tau.rgb + vec3(tau.a)));
}

// Composite local fog from far to near. Each front segment attenuates the
// radiance already accumulated from the segments behind it.
void gfGroundFogIntegrateLocalFog(
    vec3 origin,
    vec3 dir,
    float start,
    float end,
    vec3 sunDir,
    float solarFactor, vec3 surfaceDiffuse,
    out vec3 totalTransmittance,
    out vec3 directScatter,
    out vec3 environmentScatter
)
{
    totalTransmittance = vec3(1.0);
    directScatter = vec3(0.0);
    environmentScatter = vec3(0.0);
    float localLength = end - start;
    if (localLength <= 1e-4) return;

    int stepCount = clamp(int(ceil(localLength / 6.0)), 4, 32);
    float stepLength = localLength / float(stepCount);
    // Terrain uses camera up. Sky segments use their own planetary up.
    float sunCos = clamp(dot(dir, sunDir), -1.0, 1.0);
    for (int i = stepCount - 1; i >= 0; --i) {
        float segmentStart = start + float(i) * stepLength;
        float segmentMid = segmentStart + 0.5 * stepLength;
        vec3 p0 = origin + dir * (segmentMid - stepLength * 0.2886751346);
        vec3 p1 = origin + dir * (segmentMid + stepLength * 0.2886751346);
        float segmentTau = GF_LOCAL_FOG_DENSITY * (0.5 * stepLength)
                         * (gfGroundFogLocalDensity(p0, sunDir, solarFactor)
                          + gfGroundFogLocalDensity(p1, sunDir, solarFactor));
        // Skip expensive lighting work for negligible segment opacity.
        if (segmentTau <= GF_LOCAL_FOG_STEP_TAU) continue;
        float segmentTransmission = exp(-segmentTau);
        float segmentOpacity = 1.0 - segmentTransmission;
        vec3 samplePosition = origin + dir * segmentMid;
        vec3 radial = samplePosition - earth_core_position;
        float mu = solarFactor == GF_FOG_PER_SAMPLE ? dot(normalize(radial), sunDir) : sunDir.y;
        bool useMoon = mu < 0.0;
        vec3 sourceDir = useMoon ? -sunDir : sunDir;
        vec3 sourceColor = useMoon ? moon_color : light_color;
        float phase = gfGroundFogLocalPhase(useMoon ? -sunCos : sunCos);
        vec3 sourceTransmission = onlyafterT(gfAirSamplePosition(samplePosition), sourceDir)
                                * gfAirSunVisible(samplePosition, sourceDir);
        vec3 cameraAirTransmission = gfGroundFogAirTransmittanceToCamera(
            origin, dir, segmentMid);
        vec3 segmentDirectScatter = sourceColor * sourceTransmission
                               * cameraAirTransmission * (phase * segmentOpacity);
        vec3 diffuse = surfaceDiffuse;
        if (solarFactor == GF_FOG_PER_SAMPLE) {
            float radius = max(length(radial), MC_r);
            // Isotropic diffuse closure: sky E/pi and Lambertian ground radiance.
            // Approximate the ground by the subpoint and weight its solid angle.
            float horizon = sqrt(max(0.0, 1.0 - (MC_r / radius) * (MC_r / radius)));
            diffuse = (gfSkyIrradiance(mu, radius)
                          + (1.0 - horizon) * gfEarthMeanAlbedo * gfEarthIrradiance(mu)) / (2.0 * PI);
        }
        vec3 segmentEnvironmentScatter = diffuse
                                       * cameraAirTransmission * segmentOpacity;

        directScatter = directScatter * segmentTransmission + segmentDirectScatter;
        environmentScatter = environmentScatter * segmentTransmission
                           + segmentEnvironmentScatter;
        totalTransmittance *= segmentTransmission;
    }

}

// Rotate the screen-space IGN seed along the ray, not the camera projection.
// Upper 24 bits keep the golden-ratio frame step precise on long sessions.
float gfGroundFogSamplePhase()
{
#ifdef GF_FOG_IGN
    // Fog sampling remains animated even when camera TAA is off.
#ifdef GF_GROUND_FOG_COMPUTE_STAGE
    vec2 fogPixel = min(vec2(gl_GlobalInvocationID.xy) * 2.0 + vec2(1.5),
                        vec2(viewWidth, viewHeight) - 0.5);
#else
    vec2 fogPixel = gl_FragCoord.xy;
#endif
    float pixelSeed = fract(52.9829189 * fract(dot(floor(fogPixel),
        vec2(0.06711056, 0.00583715))));
    uint phaseBits = (uint(frameCounter) * 2654435769u) >> 8u;
    return fract(pixelSeed + float(phaseBits) * (1.0 / 16777216.0));
#else
    return 0.5;
#endif

}

// Split at the local shell boundaries so even a thin crossing gets a sample.
// Interpolate before the nonlinear shadow warp, exactly as for the casters.
void gfGroundFogDensityShadows(vec3 startPos, vec3 endPos, float distanceBlocks,
                              vec2 shell, vec3 sunDir, float solarFactor, out vec3 rayleighShadow,
                              out vec3 mieShadow, out vec3 localShadow)
{
#ifndef GF_AIR_FOG_RAYMARCH
    // Full visibility along the air segment. Keep optical depth and planetary occlusion.
    rayleighShadow = vec3(1.0);
    mieShadow = vec3(1.0);
    localShadow = vec3(1.0);
#else
    vec4 first = shadowProjection * (shadowModelView * vec4(startPos, 1.0));
    vec4 last = shadowProjection * (shadowModelView * vec4(endPos, 1.0));
    float budget = clamp(ceil(distanceBlocks * 0.5), 4.0, float(GF_GROUND_FOG_SHADOW_STEPS));
    vec3 sum = vec3(0.0);
    vec2 airWeight = vec2(0.0);
    vec3 rayleighSum = vec3(0.0), mieSum = vec3(0.0);
    vec3 localSum = vec3(0.0);
    float weight = 0.0;
    // Round cumulative boundaries, reserving one sample per nonempty interval.
    // Differences telescope to exactly the per-ray budget, even for thin fog.
    shell = clamp(shell, 0.0, 1.0);
    int total = int(budget);
    int middle = shell.y > shell.x ? 1 : 0;
    int endLimit = total - (shell.y < 1.0 ? 1 : 0);
    int firstEnd = clamp(int(round(shell.x * budget)), shell.x > 0.0 ? 1 : 0, endLimit - middle);
    int fogEnd = middle == 0 ? firstEnd : clamp(int(round(shell.y * budget)), firstEnd + 1, endLimit);
    // The presence mask is constant over the entire integration segment.
    bool frontLayer = gfShadowNeedsFrontLayer();
    float samplePhase = gfGroundFogSamplePhase();
    ivec4 cuts = ivec4(0, firstEnd, fogEnd, total);
    vec4 edges = vec4(0.0, shell, 1.0);
    for (int part = 0; part < 3; ++part) {
        float span = edges[part+1] - edges[part];
        if (span <= 0.0) continue;
        int count = cuts[part+1] - cuts[part];
        float dt = span / float(count);
        for (int i = 0; i < count; ++i) {
            float t = edges[part] + (float(i) + samplePhase) * dt;
            vec4 clip = mix(first, last, t);
            vec3 pos = mix(startPos, endPos, t);
            vec3 vis = gfVolumeVisibility(pos, clip, frontLayer);
            sum += vis * dt;
            // Match grafunSegmentTau. The common path length cancels during normalization.
            vec3 radial = pos - earth_core_position;
            float radius = length(radial);
            float rawAltitude = radius - MC_r;
            float altitude = max(rawAltitude, 0.0);
            if (altitude <= MC_atom_height) {
                vec2 w = dt * exp(-altitude * earth_factor / vec2(8000.0, 1200.0));
                rayleighSum += vis * w.x;
                mieSum += vis * w.y;
                airWeight += w;
            }
            if (part == 1) {
                float density = gfGroundFogRadialDensity(radial, radius, sunDir, solarFactor) * dt;
                localSum += vis * density;
                weight += density;
            }
        }
    }
    localShadow = weight > 0.0 ? localSum / weight : sum;
    rayleighShadow = airWeight.x > 0.0 ? rayleighSum / airWeight.x : sum;
    mieShadow = airWeight.y > 0.0 ? mieSum / airWeight.y : sum;
#endif
}


// Evaluate only the scalar local-ground-fog transmittance for a sky-view LUT
// direction. The value is cached in the LUT alpha channel; it is NOT applied
// to sky radiance, solar-disc color, or star radiance.
float gfGroundFogSkyRayTransmittance(vec3 origin, vec3 dir)
{
#if GF_GROUND_FOG_ENABLED == 0
    return 1.0;
#else
    if (GF_LOCAL_FOG_DENSITY == 0.0) return 1.0;

    vec2 outer = gfGroundFogSphereRoots(origin, dir, MC_r + GF_LOCAL_FOG_EFFECTIVE_HEIGHT);
    float start = max(outer.x, 0.0);
    float end = outer.y;
    if (end <= start) return 1.0;

    // Stop at the near-side ground intersection. A ray that starts below the
    // reference sphere resumes at its far-side exit, matching the fog path.
    vec2 crust = gfGroundFogSphereRoots(origin, dir, MC_r);
    if (crust.y > crust.x) {
        if (crust.x >= start) end = min(end, crust.x);
        else if (crust.y > start) start = crust.y;
    }
    if (end <= start) return 1.0;

    vec2 shell;
    float opticalDepth = gfGroundFogLocalOpticalDepth(
        origin, dir, start, end, sun_world, GF_FOG_PER_SAMPLE, shell
    );
    return exp(-max(opticalDepth, 0.0));
#endif
}

// Return the local-fog transport independently from the incoming radiance so
// the main scene can evaluate it once per half-resolution pixel.
void gfSkyLocalFogFactors(vec3 origin, vec3 dir, vec3 earlyOutColor,
                          bool allowEarlyOut, bool useShadows,
                          out vec3 transmittance, out vec3 inScatteredLight)
{
    transmittance = vec3(1.0);
    inScatteredLight = vec3(0.0);
#if GF_GROUND_FOG_ENABLED == 0
    return;
#else
    if (GF_LOCAL_FOG_DENSITY == 0.0) return;
    vec2 outer = gfGroundFogSphereRoots(origin, dir, MC_r + GF_LOCAL_FOG_EFFECTIVE_HEIGHT);
    float start = max(outer.x, 0.0);
    float end = outer.y;
    if (end <= start) return;
    vec2 crust = gfGroundFogSphereRoots(origin, dir, MC_r);
    // A tangent at sea level touches the crust without entering it.
    if (crust.y > crust.x) {
        if (crust.x >= start) end = min(end, crust.x);
        else if (crust.y > start) start = crust.y;
    }
    if (end <= start) return;

    vec3 sunDir = sun_world;
    vec3 directScatter, environmentScatter;
    gfGroundFogIntegrateLocalFog(
        origin, dir, start, end, sunDir, GF_FOG_PER_SAMPLE, vec3(0.0),
        transmittance, directScatter, environmentScatter
    );
    if (all(greaterThanEqual(transmittance, vec3(1.0)))) return;
#ifdef GF_AIR_FOG_EARLY_OUT
    vec3 unshadowed = directScatter + environmentScatter;
    if (allowEarlyOut && gfFogChangeNegligible(earlyOutColor, transmittance, unshadowed)) {
        inScatteredLight = unshadowed;
        return;
    }
#endif

    vec3 localShadow = vec3(1.0);
    if (useShadows && any(greaterThan(directScatter, vec3(0.0)))) {
        // Only the local output is consumed, so the compiler can drop air weights.
        vec3 unusedR, unusedM;
        gfGroundFogDensityShadows(origin + dir * start, origin + dir * end,
            end - start, vec2(0.0, 1.0), sunDir, GF_FOG_PER_SAMPLE, unusedR, unusedM, localShadow);
    }
    inScatteredLight = directScatter * localShadow + environmentScatter;
#endif
}

// Apply transmission to the background before adding atmospheric radiance.
// Local scattering already includes the air path back to the observer.
void gfSkyFogTransport(vec3 origin, vec3 dir, out vec3 transmittance, out vec3 inScatteredLight)
{
    gfSkyLocalFogFactors(origin, normalize(dir), vec3(0.0), false, GF_SKY_LOCAL_FOG_USE_SHADOWS,
                         transmittance, inScatteredLight);
#if defined(GF_GROUND_FOG_LUT) && defined(GF_READ_GROUND_FOG_VIEW)
    transmittance = vec3(gfReadGroundFogSkyView(normalize(dir)).a);
#endif
}

// Composite ground fog over an opaque/translucent scene segment.
// rayOrigin and surfacePosition must share camera-relative world coordinates.
void gfGroundFogFactors(vec3 rayOrigin, vec3 surfacePosition, float light,
                        vec3 earlyOutColor, bool allowEarlyOut,
                        out vec3 totalTransmittance,
                        out vec3 inScatteredLight)
{
    totalTransmittance = vec3(1.0);
    inScatteredLight = vec3(0.0);
    vec3 rayVector = surfacePosition - rayOrigin;
    float rayLength = length(rayVector);
    if (rayLength <= 1e-4)
        return;

    vec3 rayDir = rayVector / rayLength;
    float epsilon = max(1e-3, abs(MC_r) * 1e-8);

    // Minecraft depth bounds visible air. The virtual crust only occludes sky
    // rays: a camera clamped to sea level would otherwise lose all downward fog.
    vec2 atmosphereHit = intersectEarth(rayDir, rayOrigin);
    if (atmosphereHit.y <= 0.0)
        return;

    float pathStartT = max(atmosphereHit.x, 0.0);
    float pathEndT = min(rayLength, atmosphereHit.y);

    if (pathEndT - pathStartT <= 2.0 * epsilon)
        return;

    float safeStartT = pathStartT + epsilon;
    float safeEndT = pathEndT - epsilon;
    vec3 pathStart = rayOrigin + rayDir * safeStartT;
    vec3 pathEnd = rayOrigin + rayDir * safeEndT;
    float pathLength = safeEndT - safeStartT;
    vec3 midpoint = rayOrigin + rayDir * (0.5 * (safeStartT + safeEndT));

    // Both species use the same density floor. The sky LUT can jump to the
    // opposite side of the planet for an endpoint below the reference sphere.
    vec4 segmentTau = grafunSegmentTau(midpoint, rayDir, pathLength, true);

    vec3 transmittanceRayleigh = exp(-segmentTau.rgb);
    float transmittanceMie = exp(-segmentTau.a);

    vec3 sunDir = sun_world;
    vec2 shell;
    float solarFactor = gfGroundFogSolarDensity(sunDir.y);
    float localFogTau = gfGroundFogLocalOpticalDepth(
        rayOrigin,
        rayDir,
        safeStartT,
        safeEndT,
        sunDir, solarFactor, shell
    );

    // Air and terrain fog use the same single direct source.
    bool useMoon = sunDir.y < 0.0;
    vec3 sourceDir = useMoon ? -sunDir : sunDir;
    vec3 sourceSample = gfAirSamplePosition(midpoint);
    vec4 sourceTau = getOpticalDepth(sourceSample, sourceDir);
    float sourceVisibility = gfAirSunVisible(sourceSample, sourceDir);
    vec3 sourceTransmittance = exp(-(sourceTau.rgb + vec3(sourceTau.a)));
    vec3 midpointLight = (useMoon ? moon_color : light_color) * sourceTransmittance * sourceVisibility;

    float cosTheta = clamp(dot(rayDir, sourceDir), -1.0, 1.0);
    float phaseRayleigh = rayleighPhase(cosTheta);
    float phaseMie = miePhase(cosTheta);

    vec3 transmittanceLocal = vec3(1.0);
    vec3 localFogDirectScatter = vec3(0.0);
    vec3 localFogEnvironmentScatter = vec3(0.0);
    if (localFogTau > 0.0 && shell.y > shell.x) {
        float localStartT = mix(safeStartT, safeEndT, shell.x);
        float localEndT = mix(safeStartT, safeEndT, shell.y);
        gfGroundFogIntegrateLocalFog(
            rayOrigin, rayDir, localStartT, localEndT,
            sunDir, solarFactor,
            texelFetch(colortex14, GF_GENERIC_SKY_CACHE_POS, 0).rgb * light,
            transmittanceLocal, localFogDirectScatter, localFogEnvironmentScatter
        );
    }

    // Air and near-side local fog attenuate each local-fog segment's source.
    // Rayleigh and Mie retain their existing midpoint source approximation.
    float lowWeight = gfLowAirFraction(length(pathStart-earth_core_position)-MC_r,
                                       length(pathEnd-earth_core_position)-MC_r);
    vec3 airGain = mix(vec3(1.0), transmittanceLocal, lowWeight);
    vec3 scatterRayleigh = (vec3(1.0) - transmittanceRayleigh) * phaseRayleigh * airGain;
    vec3 scatterMie = vec3(1.0 - transmittanceMie) * phaseMie * airGain;

    // Background transmission combines all three independent extinction terms.
    totalTransmittance =
        transmittanceRayleigh * transmittanceMie * transmittanceLocal;

#ifdef GF_AIR_FOG_EARLY_OUT
    vec3 direct = midpointLight * (scatterRayleigh + scatterMie) + localFogDirectScatter;
    vec3 unshadowed = direct + localFogEnvironmentScatter;
    if (allowEarlyOut && gfFogChangeNegligible(earlyOutColor, totalTransmittance, unshadowed)) {
        inScatteredLight = unshadowed;
        return;
    }
#endif

    vec3 rayleighShadow = vec3(0.0), mieShadow = vec3(0.0), localShadow = vec3(0.0);
    if (any(greaterThan(midpointLight, vec3(0.0)))) {
        gfGroundFogDensityShadows(pathStart, pathEnd, pathLength, shell, sunDir, solarFactor,
                                  rayleighShadow, mieShadow, localShadow);
    }

    inScatteredLight = midpointLight *
        (rayleighShadow * scatterRayleigh + mieShadow * scatterMie)
        + localShadow * localFogDirectScatter + localFogEnvironmentScatter;
}

vec3 groundFog(vec3 sceneColor, vec3 rayOrigin, vec3 surfacePosition, float light)
{
    vec3 transmittance, inScatteredLight;
    gfGroundFogFactors(rayOrigin, surfacePosition, light, sceneColor, true,
                       transmittance, inScatteredLight);
    return sceneColor * transmittance + inScatteredLight;
}

#endif // !GRAFUN_VERTEX_STAGE

#endif // GRAFUN_GROUND_FOG_GLSL

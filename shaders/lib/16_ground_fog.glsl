#ifndef GRAFUN_GROUND_FOG_GLSL
#define GRAFUN_GROUND_FOG_GLSL

#ifndef GRAFUN_VERTEX_STAGE

// ============================================================
// GRAFUN GROUND FOG
// Independent from Atomfog() / SkyViewLUT.
// - Rayleigh and Mie use separate 1-T contributions.
// - The legacy local fog is height-only (no horizontal FBM).
// - Local fog optical depth uses 3-point Gauss-Legendre quadrature.
// - Weight direct visibility by each medium's density and interval length.
// - Local-fog higher-order scattering uses the cached generic environment light
//   from colortex14(3,0), divided by 4PI and scaled by the legacy light factor.
// - Ozone is intentionally excluded from this ground-fog model.
// ============================================================

const float GF_LOCAL_FOG_HEIGHT = 80.0;
const float GF_LOCAL_FOG_REFERENCE_SIGMA = 0.005;
const float GF_LOCAL_FOG_HEIGHT_FALLOFF = 0.05;
const int GF_GROUND_FOG_SHADOW_STEPS = 40;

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

// Local fog density retained from the simplified legacy profile.
// Horizontal FBM / Perlin modulation and wind animation are absent.
float gfGroundFogLocalDensity(vec3 p, vec3 sunDir)
{
    float altitude = length(p - earth_core_position) - MC_r;

    // Visible terrain below the reference sphere inherits sea-level density.
    if (altitude > GF_LOCAL_FOG_HEIGHT)
        return 0.0;

    float h = max(altitude, 0.0);
    vec3 up = normalize(p - earth_core_position);
    float sunMu = clamp(dot(up, sunDir), -1.0, 1.0);
    float horizonFactor = clamp(1.0 - sunMu * sunMu, 0.0, 1.0);

    return GF_LOCAL_FOG_REFERENCE_SIGMA
         * pow(horizonFactor, 10.0)
         * exp(-GF_LOCAL_FOG_HEIGHT_FALLOFF * h);
}

// Integrate local fog only over the part of the ray that intersects the
// near-ground 80-unit shell. Clipping first prevents a long atmosphere ray
// from missing this thin layer with its quadrature nodes.
float gfGroundFogLocalOpticalDepth(
    vec3 rayOrigin,
    vec3 rayDir,
    float pathStartT,
    float pathEndT,
    vec3 sunDir,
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
        MC_r + GF_LOCAL_FOG_HEIGHT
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

    float d0 = gfGroundFogLocalDensity(p0, sunDir);
    float d1 = gfGroundFogLocalDensity(p1, sunDir);
    float d2 = gfGroundFogLocalDensity(p2, sunDir);

    return GF_LOCAL_FOG_DENSITY * localLength * (
          (5.0 / 18.0) * d0
        + (8.0 / 18.0) * d1
        + (5.0 / 18.0) * d2
    );
#endif
}

// Split at the local shell boundaries so even a thin crossing gets a sample.
// Interpolate before the nonlinear shadow warp, exactly as for the casters.
void gfGroundFogDensityShadows(vec3 startPos, vec3 endPos, float distanceBlocks,
                              vec2 shell, vec3 sunDir, out vec3 rayleighShadow,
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
    ivec4 cuts = ivec4(0, firstEnd, fogEnd, total);
    vec4 edges = vec4(0.0, shell, 1.0);
    for (int part = 0; part < 3; ++part) {
        float span = edges[part+1] - edges[part];
        if (span <= 0.0) continue;
        int count = cuts[part+1] - cuts[part];
        float dt = span / float(count);
        for (int i = 0; i < count; ++i) {
            float t = edges[part] + (float(i) + 0.5) * dt;
            vec4 clip = mix(first, last, t);
            vec3 vis = gfFogShadow(clip);
            sum += vis * dt;
            // Match grafunSegmentTau. The common path length cancels during normalization.
            vec3 pos = mix(startPos, endPos, t);
            float altitude = max(length(pos - earth_core_position) - MC_r, 0.0);
            if (altitude <= MC_atom_height) {
                vec2 w = dt * exp(-altitude * earth_factor / vec2(8000.0, 1200.0));
                rayleighSum += vis * w.x;
                mieSum += vis * w.y;
                airWeight += w;
            }
            if (part == 1) {
                float density = gfGroundFogLocalDensity(pos, sunDir) * dt;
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

vec3 gfGroundFogGenericEnvironmentLight()
{
    return texelFetch(colortex14, ivec2(3, 0), 0).rgb;
}

// Sky radiance already includes atmospheric scattering and transmission.
// Only integrate the local shell on the air side of the current interface.
vec3 gfSkyLocalFog(vec3 skyColor, vec3 origin, vec3 dir)
{
#if GF_GROUND_FOG_ENABLED == 0
    return skyColor;
#else
    if (GF_LOCAL_FOG_DENSITY == 0.0) return skyColor;
    vec2 outer = gfGroundFogSphereRoots(origin, dir, MC_r + GF_LOCAL_FOG_HEIGHT);
    float start = max(outer.x, 0.0);
    float end = outer.y;
    if (end <= start) return skyColor;
    vec2 crust = gfGroundFogSphereRoots(origin, dir, MC_r);
    // A tangent at sea level touches the crust without entering it.
    if (crust.y > crust.x) {
        if (crust.x >= start) end = min(end, crust.x);
        else if (crust.y > start) start = crust.y;
    }
    if (end <= start) return skyColor;

    vec3 sunDir = normalize(sun_world);
    vec2 shell;
    float tau = gfGroundFogLocalOpticalDepth(origin, dir, start, end, sunDir, shell);
    if (tau <= 0.0) return skyColor;

    vec3 mid = origin + dir * (0.5 * (start + end));
    vec4 sunTau = getOpticalDepth(mid, sunDir);
    vec3 sunlight = light_color * exp(-sunTau.rgb - sunTau.a) * sunCanReachPoint(mid, sunDir);
    vec3 localShadow = vec3(0.0);
    if (any(greaterThan(sunlight, vec3(0.0)))) {
        // Only the local output is consumed, so the compiler can drop air weights.
        vec3 unusedR, unusedM;
        gfGroundFogDensityShadows(origin + dir * start, origin + dir * end,
            end - start, vec2(0.0, 1.0), sunDir, unusedR, unusedM, localShadow);
    }
    float transmission = exp(-tau);
    float phase = miePhase(clamp(dot(dir, sunDir), -1.0, 1.0));
    return skyColor * transmission + sunlight * localShadow * ((1.0 - transmission) * phase)
         + gfGroundFogGenericEnvironmentLight() * tau;
#endif
}

// Composite ground fog over an opaque/translucent scene segment.
// rayOrigin and surfacePosition must share camera-relative world coordinates.
vec3 groundFog(
    vec3 sceneColor,
    vec3 rayOrigin,
    vec3 surfacePosition,
    float light
)
{
    vec3 rayVector = surfacePosition - rayOrigin;
    float rayLength = length(rayVector);
    if (rayLength <= 1e-4)
        return sceneColor;

    vec3 rayDir = rayVector / rayLength;
    float epsilon = max(1e-3, abs(MC_r) * 1e-8);

    // Minecraft depth bounds visible air. The virtual crust only occludes sky
    // rays: a camera clamped to sea level would otherwise lose all downward fog.
    vec2 atmosphereHit = intersectEarth(rayDir, rayOrigin);
    if (atmosphereHit.y <= 0.0)
        return sceneColor;

    float pathStartT = max(atmosphereHit.x, 0.0);
    float pathEndT = min(rayLength, atmosphereHit.y);

    if (pathEndT - pathStartT <= 2.0 * epsilon)
        return sceneColor;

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

    vec3 sunDir = normalize(sun_world);
    vec2 shell;
    float localFogTau = gfGroundFogLocalOpticalDepth(
        rayOrigin,
        rayDir,
        safeStartT,
        safeEndT,
        sunDir, shell
    );
    float transmittanceLocal = exp(-localFogTau);

    // One solar source sample at the midpoint of the effective path.
    vec3 sunSample = gfAirSamplePosition(midpoint);
    vec4 sunTau = getOpticalDepth(sunSample, sunDir);
    vec3 sunTransmittance = exp(-(sunTau.rgb + vec3(sunTau.a)));
    float sunGeometricVisibility = sunCanReachPoint(sunSample, sunDir);
    vec3 midpointSunLight = light_color * sunTransmittance * sunGeometricVisibility;

    vec3 rayleighShadow = vec3(0.0), mieShadow = vec3(0.0), localShadow = vec3(0.0);
    if (any(greaterThan(midpointSunLight, vec3(0.0)))) {
        gfGroundFogDensityShadows(pathStart, pathEnd, pathLength, shell, sunDir,
                                  rayleighShadow, mieShadow, localShadow);
    }

    float cosTheta = clamp(dot(rayDir, sunDir), -1.0, 1.0);
    float phaseRayleigh = rayleighPhase(cosTheta);
    float phaseMie = miePhase(cosTheta);

    // Deliberate independent-species approximation:
    // each species contributes its own (1-T)*phase term; cross-extinction
    // between Rayleigh, Mie and local fog is not included in the source terms.
    vec3 scatterRayleigh = (vec3(1.0) - transmittanceRayleigh) * phaseRayleigh;
    vec3 scatterMie = vec3(1.0 - transmittanceMie) * phaseMie;
    vec3 scatterLocal = vec3(1.0 - transmittanceLocal) * phaseMie;

    // The spherical mean already includes isotropic phase normalization.
    vec3 localFogHighOrder = vec3(0.0);
#ifdef GF_LOCAL_FOG
    localFogHighOrder = gfGroundFogGenericEnvironmentLight() * localFogTau * light;
#endif

    vec3 inScatteredLight = midpointSunLight *
        (rayleighShadow * scatterRayleigh + mieShadow * scatterMie
         + localShadow * scatterLocal)
        + localFogHighOrder;

    // Background transmission combines all three independent extinction terms.
    vec3 totalTransmittance =
        transmittanceRayleigh * transmittanceMie * transmittanceLocal;

    return sceneColor * totalTransmittance + inScatteredLight;
}

#endif // !GRAFUN_VERTEX_STAGE

#endif // GRAFUN_GROUND_FOG_GLSL

#include "/lib/screen_shadow.glsl"
#if defined(GF_WATER_FOG_CAUSTICS) && GF_FOG_CAUSTIC_MODE == 1
#define GF_VOLUME_REFRACTED_FOCUS
#endif
#include "/lib/water_sunlight.glsl"
#include "/lib/water_waves.glsl"

vec3 gfWaterSkySlot(ivec2 slot)
{
#ifdef GF_BUILD_DEEP_FOG
    return gfCurrentSkySlot(slot);
#else
    return texelFetch(colortex14, slot, 0).rgb;
#endif
}

// 12 view samples are the measured cost/quality knee once TAA is enabled.
const int gfWaterViewSteps = 12;
const float gfWaterPhaseG = 0.56;

// Relative to isotropic scattering. Keep the broad lobe for side views.
float gfWaterSunPhase(float cosTheta)
{
    const float g = gfWaterPhaseG;
    float a = 1.0 + g*g - 2.0*g*clamp(cosTheta, -1.0, 1.0);
    float hg = (1.0 - g*g) / (a * sqrt(a));
    return mix(1.0, hg, 0.58);
}

// Change the substep only. The integral still covers the entire segment.
float gfWaterStepOffset()
{
#ifdef GF_WATER_FOG_COMPUTE_STAGE
    vec2 fogPixel = min(vec2(gl_GlobalInvocationID.xy) * 2.0 + vec2(1.5),
                        vec2(viewWidth, viewHeight) - 0.5);
#else
    vec2 fogPixel = gl_FragCoord.xy;
#endif
    float p = fract(52.9829189 * fract(dot(floor(fogPixel), vec2(0.06711056, 0.00583715))));
#ifdef TAA
    // A 16-frame cycle repeats faster than TAA's ~33-frame history and leaves
    // a beat pattern. Top 24 bits of the golden-ratio Weyl sequence keep a
    // non-repeating, high-precision phase for long sessions.
    uint phaseBits = uint(frameCounter) * 2654435769u;
    return fract(p + float(phaseBits >> 8u) * (1.0 / 16777216.0));
#else
    return mix(0.5, p, 0.75);
#endif
}


vec3 gfFogShadowUV(vec4 clip)
{
    return 0.5 * distortShadowClipPos(clip.xyz) / clip.w + 0.5;
}

bool gfFogInMap(vec3 uvz)
{
    return all(greaterThanEqual(uvz, vec3(0))) && all(lessThan(uvz, vec3(1)));
}

// Standard single-map sunlight beam: test the sample against opaque blockers,
// then read the transparent water surface from the normal shadow map. The
// dual-orthographic path does not use this function or any sun-direction march.
vec3 gfWaterSunBeam(vec3 samplePos, vec4 origin, float depth, float ct, vec3 flatEntry,
                    bool checked, bool hitEntry, vec4 caster, float path)
{
    vec3 beam = gfVolumeVisibility(samplePos, origin);
    if (all(equal(beam, vec3(0.0)))) return vec3(0.0);

    // Reuse this step's interface test only. A different step has a new ray.
    if (!checked) hitEntry = gfWaterShadowEntry(origin, caster, path);
    float waterPath = hitEntry ? path : depth / ct;
    float interfaceT = -1.0;
    if (hitEntry)
        interfaceT = gfShadowWaterInterface(caster, flatEntry);
    if (interfaceT < 0.0)
        interfaceT = gfWaveSunTransmission(
            gfBakedSlope(cameraPosition.xz + flatEntry.xz), flatEntry);

    return beam * interfaceT * gfWaterTransmission(waterPath);
}

// Positive gap means the ray has crossed the opaque depth behind the water.
float gfRefractionGap(vec3 viewPos, out vec2 uv)
{
    vec4 clip = gbufferProjection * vec4(viewPos, 1.0);
    if (clip.w <= 1e-5) return -1e10;
    vec2 ndc = clip.xy / clip.w;
    uv = ndc * 0.5 + 0.5;
#ifdef TAA
    uv += 0.5 * djlitter;
#endif
    if (any(lessThan(uv, vec2(0))) || any(greaterThanEqual(uv, vec2(1)))) return -1e10;
    float z = textureLod(depthtex1, uv, 0.0).r;
#ifdef DISTANT_HORIZONS
    if (z >= 1.0) {
        float dh = textureLod(dhDepthTex1, uv, 0.0).r;
        if (dh >= 1.0) return -1e10;
        return gfDhViewPosition(ndc * 0.5 + 0.5, dh).z - viewPos.z;
    }
#endif
    if (z >= 1.0) return -1e10;
    vec4 p = gbufferProjectionInverse * vec4(ndc, z * 2.0 - 1.0, 1.0);
    return p.z / p.w - viewPos.z;
}

vec3 gfMarchWaterView(vec3 background, vec3 startPos, vec3 endPos, bool hasSurface, bool trace, bool surfaceAtStart, bool deepMiss, out bool found)
{
    found = false;
    if (GF_WATER_DENSITY == 0.0 && !trace) return background;
    vec3 segment = endPos - startPos;
    float distanceInWater = length(segment);
    if (distanceInWater <= 1e-5) return background;
#if GF_GROUND_FOG_ENABLED != 0 || defined(GF_VOXEL_RT)
    vec3 ambient = gfWaterSkySlot(ivec2(3, 0));
#elif !defined(Realtime_Skylight)
    vec3 ambient = gfWaterSkySlot(ivec2(0, 0)) / (2.0 * PI);
#else
    vec3 ambient = vec3(0.0);
#endif
    // Ambient is already a spherical mean. Only the solar phase needs normalization.
    vec3 weight = gfWaterSigmaS / gfWaterSigmaT;
    // Share a tangent frame over this water segment. Sample heights remain radial.
    vec3 reference = surfaceAtStart ? startPos : endPos;
    vec3 up = gfLocalUp(reference);
    float mu = clamp(dot(up, sun_world), 0.0, 1.0);
    vec3 endT = gfWaterTransmission(distanceInWater);
    if (mu <= 0.0 && !trace) return mix(ambient * weight, background, endT);

#ifdef GF_DUAL_WATER_SHADOW
    vec3 toSun = gfWaterSunDirection(sun_world);
    float ct = max(dot(up, toSun), 1e-6);
#else
    // The standard shadow map has no refracted-light layer. Keep sunlight on
    // its air/shadow projection direction so one depth lookup covers the path.
    vec3 toSun = sun_world;
    float ct = max(mu, 1e-6);
#endif
    vec3 viewDir = segment / distanceInWater;
#ifdef GF_DUAL_WATER_SHADOW
    // The light-space frame is constant along this view segment. Build it
    // once instead of rebuilding the same matrix for every volume sample.
    vec3 activeWaterLight = gfWaterActiveLightDirection();
    mat3 activeWaterFrame = gfWaterShadowFrame(activeWaterLight);
#endif
#ifdef Realtime_Sunlight
    // The solar cache is not written in this mode.
    vec3 solar = light_color * onlyafterT(gfAirSamplePosition(startPos), sun_world);
#else
    vec3 solar = gfWaterSkySlot(ivec2(3, 1));
#endif
    solar *= gfWaterSunPhase(dot(viewDir, toSun)) / (4.0 * PI);
    // An SSR miss has no shadow-map geometry. Use the tangent plane at
    // the reflection point for both entry depth and solar transmission.
    float descent = max(-dot(viewDir, up), 0.0);
    if (deepMiss) solar *= gfWaterInterfaceT(mu);
    vec4 origin = shadowProjection * (shadowModelView * vec4(startPos, 1.0));
    vec4 delta = shadowProjection * (shadowModelView * vec4(viewDir, 0.0));
    vec4 lightStep = shadowProjection * (shadowModelView * vec4(toSun, 0.0));

    // Shadow water is flat. Reuse the first visible level on this segment,
    // falling back to the visible interface until a valid marker is found.
    float surfaceY = gfRadialHeight(reference);
    bool measuredLevel = false;
#ifdef GF_DEEP_FOG_CACHE
    // Use deterministic midpoints for a shared value that persists across frames.
    float offset = deepMiss ? 0.5 : gfWaterStepOffset();
#else
    float offset = gfWaterStepOffset();
#endif
    // Spend more samples near the viewer. At density 2.0 this is the tested
    // 0.055 value; scaling with density keeps the quadrature balanced when
    // the water becomes clearer or denser.
    float rate = max(0.0275 * GF_WATER_DENSITY, 1e-4);
    vec3 startVS = (gbufferModelView * vec4(startPos, 1.0)).xyz;
    vec3 dirVS = mat3(gbufferModelView) * viewDir;
    float reach = trace ? max(distanceInWater, min(120.0, distanceInWater * 1.6 + 2.0)) : distanceInWater;
    bool searching = trace;
    float span = 1.0 - exp(-rate * reach);
    float prev = 0.0;

    vec3 T = vec3(1.0);
    vec3 fog = vec3(0.0);
    for (int i = 0; i < gfWaterViewSteps; ++i) {
        float u = (float(i) + offset) / float(gfWaterViewSteps);
        float uEnd = float(i + 1) / float(gfWaterViewSteps);
        float t = -log(max(1.0 - span * u, 1e-7)) / rate;
        float edge = (i + 1 == gfWaterViewSteps) ? reach : -log(1.0 - span * uEnd) / rate;
        bool hit = false;
        vec2 hitUV;
        if (searching && gfRefractionGap(startVS + dirVS * edge, hitUV) >= 0.0) {
            searching = false;
            float lo = prev;
            float hi = edge;
            for (int j = 0; j < 5; ++j) {
                float mid = 0.5 * (lo + hi);
                vec2 probe;
                if (gfRefractionGap(startVS + dirVS * mid, probe) >= 0.0) {
                    hi = mid;
                    hitUV = probe;
                } else lo = mid;
            }
            float gap = gfRefractionGap(startVS + dirVS * hi, hitUV);
            hit = gap >= 0.0 && gap < 0.15 + hi - lo &&
                  textureLod(colortex8, hitUV, 0.0).b > 0.5;
            if (hit) {
                edge = hi;
                t = mix(prev, edge, offset);
            }
        }
        vec3 nextT = gfWaterTransmission(edge);

        if (deepMiss) {
            float depth = t * descent;
            vec3 incoming = ambient * gfWaterTransmission(depth)
                          + solar * gfWaterTransmission(depth / ct);
            fog += (T - nextT) * incoming;
            T = nextT;
            continue;
        }
        vec4 pos = origin + t * delta;
        vec3 samplePos = startPos + t * viewDir;
        float y = gfRadialHeight(samplePos);
#ifdef GF_DUAL_WATER_SHADOW
        GfWaterRay ray;
        bool dualHit = mu > 0.0 && gfWaterRayAtWithFrame(samplePos, gfPointReceiver(), activeWaterLight, activeWaterFrame, ray);
        if (dualHit) {
            surfaceY = gfRadialHeight(ray.entryPos);
            measuredLevel = true;
        }
#endif
        bool checked = mu > 0.0 && !measuredLevel;
        bool hitEntry = false;
        float path = 0.0;
        vec4 marker = vec4(0.0);
        if (checked) {
            hitEntry = gfWaterShadowEntry(pos, marker, path);
            if (hitEntry) {
                surfaceY = y + path * mu;
                measuredLevel = true;
            }
        }

        vec3 incoming = ambient;
        if (mu > 0.0 && (measuredLevel || hasSurface)) {
            float depth = max(surfaceY - y, 0.0);
            vec3 beam;
#ifdef GF_DUAL_WATER_SHADOW
            if (dualHit) {
                // One water depth comparison plus the existing air-side map.
                // Extinction over the known path is analytic.
                beam = vec3(0.0);
                if (ray.visibility > 0.0) {
                    beam = gfVolumeVisibility(ray.entryPos, ray.airClip);
                    beam *= ray.visibility * gfDualInterface(ray) * gfWaterTransmission(ray.path);
                }
            } else beam = vec3(0.0);
#else
            vec3 flatEntry = spherical_unmapping(samplePos + toSun * (depth / ct));
            beam = gfWaterSunBeam(samplePos, pos, depth, ct, flatEntry, checked, hitEntry, marker, path);
#endif
#ifdef GF_WATER_FOG_CAUSTICS
            // Keep shadow jitter, but sample caustics at a stable interval midpoint.
            if (any(greaterThan(beam, vec3(0.0)))) {
                float midT = 0.5 * (prev + edge);
                vec3 midPos = startPos + midT * viewDir;
                float midDepth = max(surfaceY - gfRadialHeight(midPos), 0.0);
                vec3 q = gfFogShadowUV(origin + midT * delta + lightStep * (midDepth / ct));
                vec4 caster;
                float entry;
                if (gfFogInMap(q) && gfWaterShadowMarker(q.xy, caster, entry) && gfShadowWaterHasWaves(caster)) {
#ifdef GF_VOLUME_REFRACTED_FOCUS
                    vec3 anchor = spherical_unmapping(midPos + toSun * (midDepth / ct));
                    beam *= gfCausticChannels(anchor, up, midDepth, gfShadowWaterBaseSlope(caster), false).x;
#else
                    float code = caster.b * 255.0;
                    beam *= code / (256.0 - code);
#endif
                }
            }
#endif
            incoming = ambient * gfWaterTransmission(depth) + solar * beam;
        }
        // Integrate the full, unequal interval even when the sample moves.
        fog += (T - nextT) * incoming;
        if (hit) {
            found = true;
            return gfSceneHdrSample(colortex0, hitUV, 0.0).rgb * nextT + weight * fog;
        }
        prev = edge;
        T = nextT;
    }
    return background * endT + weight * fog;
}

vec3 gfMarchWaterView(vec3 background, vec3 startPos, vec3 endPos, bool hasSurface,
                      bool trace, bool surfaceAtStart, bool deepMiss)
{
    bool unused;
    return gfMarchWaterView(background, startPos, endPos, hasSurface, trace, surfaceAtStart, deepMiss, unused);
}

vec3 gfDeepWaterFallback(vec3 surface, vec3 dir)
{
#ifdef GF_DEEP_FOG_CACHE
    return texelFetch(colortex14, ivec2(8, 1), 0).rgb;
#else
    return gfMarchWaterView(vec3(0.0), surface, surface + dir * 11000.0, true, false, true, true);
#endif
}

vec3 gfWaterFog(vec3 background, vec3 startPos, vec3 endPos, bool hasSurface)
{
    return gfMarchWaterView(background, startPos, endPos, hasSurface, false, isEyeInWater != 1, false);
}

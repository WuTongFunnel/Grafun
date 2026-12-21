#include "/lib/water_absorption.glsl"
#include "/lib/water_shadow_entry.glsl"
#include "/lib/water_shadow_space.glsl"

const float gfAirWaterEta = 1.0 / GF_WATER_IOR;

bool gfWaterActiveLightIsSun()
{
    return dot(gfWaterActiveLightDirection(), normalize(sun_world)) > 0.0;
}

float gfWaterLightCosT(float mu)
{
    return sqrt(1.0 - gfAirWaterEta * gfAirWaterEta * (1.0 - mu * mu));
}

// Snell refraction in the tangent frame of the local water surface.
vec3 gfWaterToLight(vec3 up, float mu, float ct)
{
    vec3 lightDir = gfWaterActiveLightDirection();
    return gfAirWaterEta * (lightDir - up * mu) + up * ct;
}

// Compatibility aliases used by the separate volumetric water-fog code.
float gfWaterSunCosT(float mu) { return gfWaterLightCosT(mu); }
vec3 gfWaterToSun(vec3 up, float mu, float ct) { return gfWaterToLight(up, mu, ct); }

float gfWaterInterfaceT(float mu);

float gfWaveLightTransmission(vec2 slope, vec3 flatEntry)
{
    vec3 n = gfBendNormal(flatEntry, vec3(-slope.x, 1.0, -slope.y));
    float mu = clamp(dot(n, gfWaterActiveLightDirection()), 0.0, 1.0);
    return gfWaterInterfaceT(mu);
}
float gfWaveSunTransmission(vec2 slope, vec3 flatEntry)
{
    return gfWaveLightTransmission(slope, flatEntry);
}

float gfWaterInterfaceT(float mu)
{
    if (mu <= 0.0) return 0.0;
    const float eta = gfAirWaterEta;
    float ct = gfWaterLightCosT(mu);
    float rs = (eta * mu - ct) / (eta * mu + ct);
    float rp = (mu - eta * ct) / (mu + eta * ct);
    return 1.0 - 0.5 * (rs * rs + rp * rp);
}

vec2 gfShadowWaterSlope(vec2 rg)
{
    return (rg * 255.0 - 128.0) / 127.0;
}

#if defined(GF_WATER_CAUSTICS) || defined(GF_VOLUME_REFRACTED_FOCUS)
#include "/lib/water_waves.glsl"

vec3 gfCausticSlope(vec3 n, vec3 up, float eta)
{
    vec3 ray = refract(-gfWaterActiveLightDirection(), n, eta);
    float down = -dot(ray, up);
    return (ray + down * up) / max(down, 1e-6);
}

// Share the four wave normals across wavelengths. Fog uses the green channel.
vec3 gfCausticChannels(vec3 entry, vec3 up, float depth, bool disperse)
{
    const float h = 0.10;
    vec2 pos = cameraPosition.xz + entry.xz;
    vec2 slope = gfBakedSlope(pos);
    vec3 H = gfBakedCurvature(pos).rgb;
    vec3 x = gfBendNormal(entry, vec3(1,0,0));
    vec3 z = normalize(cross(x, up));
    x = cross(up, z);
    vec3 normals[4];
    for (int i = 0; i < 4; ++i) {
        // Local linearization of the slope; refract with the active celestial light and IOR.
        vec2 wave = slope + ((i & 1) == 0 ? h : -h) * (i < 2 ? H.xy : H.yz);
        normals[i] = gfBendNormal(entry, vec3(-wave.x, 1.0, -wave.y));
    }
    const vec3 iorRGB = vec3(GF_WATER_IOR) + vec3(-0.002, 0.0, 0.005);
    vec3 gain = vec3(1.0);
    for (int c = 0; c < (disperse ? 3 : 1); ++c) {
        float eta = disperse ? 1.0 / iorRGB[c] : gfAirWaterEta;
        vec3 jx = x + (depth / (2.0*h)) *
            (gfCausticSlope(normals[0], up, eta) - gfCausticSlope(normals[1], up, eta));
        vec3 jz = z + (depth / (2.0*h)) *
            (gfCausticSlope(normals[2], up, eta) - gfCausticSlope(normals[3], up, eta));
        gain[c] = 1.0 / max(abs(dot(cross(jz, jx), up)), 1e-6);
    }
    return gain;
}

vec3 gfSurfaceCaustics(vec3 entry, vec3 up, float depth)
{
#ifdef GF_RGB_CAUSTICS
    return gfCausticChannels(entry, up, depth, true);
#else
    return gfCausticChannels(entry, up, depth, false).xxx;
#endif
}

#endif

#ifdef GF_DUAL_WATER_SHADOW
#include "/lib/water_waves.glsl"
#include "/lib/water_shadow_query.glsl"

// Use the water marker at the actual air/water crossing for Fresnel. The
// marker may itself be hidden by a colored transparent air-side caster.
float gfDualInterface(GfWaterRay ray)
{
    // Missing distant chunk geometry is represented by a flat sea-level
    // interface. Use the procedural wave slope instead of sampling an
    // unrelated/out-of-range shadow-color texel.
    if (ray.fallbackSea) {
        vec3 flatPos = spherical_unmapping(ray.entryPos);
        return gfWaveLightTransmission(
            gfBakedSlope(cameraPosition.xz + flatPos.xz), flatPos);
    }
    vec2 uv = 0.5 * distortShadowClipPos(ray.airClip.xyz).xy / ray.airClip.w + 0.5;
    vec4 caster;
    float entry;
    vec3 flatPos = spherical_unmapping(ray.entryPos);
    bool water = gfWaterShadowMarker(uv, caster, entry);
    vec2 slope = water ? gfShadowWaterSlope(caster.rg)
        : gfBakedSlope(cameraPosition.xz + flatPos.xz);
    return gfWaveLightTransmission(slope, flatPos);
}
#endif

// On a dual-map hit, pass the air-side crossing back to the existing PCF
// caller. Testing the original clip as well would double-shadow the receiver.
vec3 gfWaterSunlight(inout vec4 clip, vec3 receiver, vec3 up, inout GfShadowReceiver query, float viewZ,
                      out vec3 receiverLight
#ifdef DISTANT_HORIZONS
    , bool useDh
#endif
)
{
    // Classify the receiver, not the camera. A submerged bottom is lit
    // from the refracted direction even when the observer is above water.
    vec3 normal = query.normal;
    vec3 activeLight = gfWaterActiveLightDirection();
    receiverLight = activeLight;
    float mu = clamp(dot(up, activeLight), 0.0, 1.0);
    if (mu <= 0.0 || clip.w <= 0.0) return vec3(1.0);
    float depth, path;
    vec3 entryPos;
    vec3 transmission;
#ifdef GF_DUAL_WATER_SHADOW
    GfWaterRay ray;
#ifdef GF_WATER_PLANE_CLASSIFICATION
    // Classification-only optimization: reject receivers above the sea plane.
    // All receivers that pass still use the exact same dual-ortho query,
    // surface lookup/fallback, blocker visibility, PCF, and interface path.
    if (!gfWaterReceiverBelowSeaLevel(receiver)) return vec3(1.0);
#endif
    if (gfWaterRayAt(receiver, query, activeLight, ray)) {
        receiverLight = ray.toLight;
        clip = ray.airClip;
        // Only the underwater leg terminates on the shaded surface. The air
        // leg starts at the interface, so a deeper bottom cannot block it.
        query = gfPointReceiver();
        if (ray.visibility <= 0.0) return vec3(0.0);
        path = ray.path;
        entryPos = ray.entryPos;
        depth = max(gfRadialHeight(entryPos) - gfRadialHeight(receiver), 0.0);
        transmission = vec3(ray.visibility * gfDualInterface(ray));
    } else {
#endif
        vec4 caster;
        float rayLength;
        if (!gfWaterShadowEntry(clip, caster, rayLength)) return vec3(1.0);
        depth = rayLength * mu;
#ifdef GF_DUAL_WATER_SHADOW
        receiverLight = gfWaterSunDirection(activeLight);
        vec3 toLight = receiverLight;
        path = depth / max(dot(up, toLight), 1e-6);
#else
        float ct = gfWaterLightCosT(mu);
        path = depth / ct;
        vec3 toLight = gfWaterToLight(up, mu, ct);
#endif
#if defined(GF_WATER_CAUSTICS) && !defined(GF_DUAL_WATER_SHADOW)
        entryPos = receiver + activeLight * rayLength;
#else
        entryPos = receiver + toLight * path;
        vec4 surface = clip + shadowProjection * (shadowModelView * vec4(toLight * path, 0.0));
        vec2 uv = 0.5 * distortShadowClipPos(surface.xyz).xy / surface.w + 0.5;
        vec4 water;
        float entry;
        if (gfWaterShadowMarker(uv, water, entry)) caster = water;
#endif
        transmission = vec3(gfWaveLightTransmission(gfShadowWaterSlope(caster.rg), spherical_unmapping(entryPos)));
#ifdef GF_DUAL_WATER_SHADOW
    }
#endif

#ifdef GF_WATER_CAUSTICS
#ifdef GF_CAUSTIC_PIXEL_FILTER
    // Project quarter-pixel offsets onto the local receiver plane.
    vec2 scale = vec2(gbufferProjectionInverse[0][0], gbufferProjectionInverse[1][1]);
#ifdef DISTANT_HORIZONS
    if (useDh) scale = vec2(dhProjectionInverse[0][0], dhProjectionInverse[1][1]);
#endif
    vec2 quarter = -0.5 * viewZ * scale / vec2(viewWidth, viewHeight);
    vec3 dx = gbufferModelViewInverse[0].xyz * quarter.x;
    vec3 dy = gbufferModelViewInverse[1].xyz * quarter.y;
    vec3 eyeRay = normalize(receiver - gbufferModelViewInverse[3].xyz);
    float ndv = dot(normal, eyeRay);
    if (abs(ndv) > 1e-4) {
        dx -= eyeRay * (dot(normal, dx) / ndv);
        dy -= eyeRay * (dot(normal, dy) / ndv);
    }
    // Share the center shadow and Fresnel sample, varying entry and depth.
    vec3 sumGain = vec3(0.0);
#ifdef GF_DUAL_WATER_SHADOW
    vec3 entrySlope = receiverLight / max(dot(receiverLight, up), 1e-6);
#endif
    for (int i = 0; i < 4; ++i) {
        vec3 delta = ((i & 1) == 0 ? -dx : dx) + (i < 2 ? -dy : dy);
        float d = max(depth - dot(delta, up), 0.0);
#ifdef GF_DUAL_WATER_SHADOW
        vec3 anchor = spherical_unmapping(entryPos + delta + entrySlope * (d - depth));
#else
        vec3 anchor = spherical_unmapping(receiver + delta + activeLight * (d / mu));
#endif
        sumGain += gfSurfaceCaustics(anchor, up, d);
    }
    transmission *= 0.25 * sumGain;
#else
    transmission *= gfSurfaceCaustics(spherical_unmapping(entryPos), up, depth);
#endif
#endif
    return transmission * gfWaterTransmission(path);
}

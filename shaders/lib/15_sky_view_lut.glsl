#ifndef GRAFUN_SKYVIEW_SCATTERING_ONLY_GLSL
#define GRAFUN_SKYVIEW_SCATTERING_ONLY_GLSL

// Hillaire 2020 Sky-View LUT parameterization (scattering and low-altitude airglow).
// X: mirror one half-plane for uniform illumination.
// Y: quadratic angular mapping on each side of the geometric ground horizon.
//    Half the texels represent directions above the horizon, half below.
// Match the paired allocations in shaders.properties.
const int GF_SKY_SIDE_WIDTH = 200;
const ivec2 GF_SKYVIEW_SIZE = ivec2(GF_SKY_SIDE_WIDTH, 100);
const ivec2 GF_OCEAN_SIZE = ivec2(GF_SKYVIEW_SIZE.x, GF_SKYVIEW_SIZE.y / 2);

// Deferred1 reads colortex13 (previous frame main) and writes to its alt
// buffer; Iris flips the buffers after the pass.  We store cache metadata in
// the alpha channel of a few LUT texels, leaving all RGB scattering intact.
// Texel (x,0) alpha: 0=signature, 1=solar zenith, 2=horizon zenith,
//                    3=camera altitude, 4=moon integration state.
#ifdef AIRGLOW
const float gfSkyBaseSignature = 2036.0;
// Distinguish calibrated airglow from a cached legacy brightness at the same slider value.
#ifdef GF_AIRGLOW_SCATTERING
const float gfAirglowCacheSetting = 1024.0 + float(AIRGLOW_BRIGHTNESS);
#else
const float gfAirglowCacheSetting = 1536.0 + float(AIRGLOW_BRIGHTNESS);
#endif
// Metadata slot must not overlap Earth rotation state (14..26).
const int GF_AIRGLOW_CACHE_X = 27;
// The green oxygen emission shell starts at 80 km (red at 145 km).
// Below the first shell use the cached contribution; at the shell switch directly.
bool gfUseDirectAirglow(float altitude)
{
    return altitude * earth_factor >= 80000.0;
}
#else
const float gfSkyBaseSignature = 2035.0;
#endif
const float gfStarSignature = gfSkyBaseSignature + 15.0;
// Separate metadata after the Earth and airglow slots.
const int GF_SKY_SCENE_SCALE_X = 28;
const int GF_SKY_FOG_REFRESH_FRAME_X = 29;
const int GF_SKY_FOG_DENSITY_X = 30;

// Local solar elevation alone determines density, identical at dawn and dusk.
float gfGroundFogSolarDensity(float mu)
{
    const float day = 1.0 / (1.0 + exp(8.0 * (1.0 - 0.145)));
    const float night = 1.0 / (1.0 + exp(8.0 * (-1.0 - 0.145)));
    float weight = 1.0 / (1.0 + exp(8.0 * (mu - 0.145)));
    return mix(0.166, 1.0, clamp((weight - day) / (night - day), 0.0, 1.0));
}
#ifdef GF_GROUND_FOG_LUT
#if GF_GROUND_FOG_ENABLED != 0
const float gfGroundFogCacheSignature =
    1200.0 + float(int(GF_LOCAL_FOG_DENSITY * 100.0 + 0.5));
#else
const float gfGroundFogCacheSignature = 1099.0;
#endif
#else
const float gfGroundFogCacheSignature = 0.0;
#endif
#if GF_GROUND_FOG_ENABLED != 0
// The ocean LUT includes local-fog radiance even when the separate fog LUT is off.
const float gfGroundFogPhaseCacheSignature =
    32768.0 * (1.0 + float(int(GF_LOCAL_FOG_G * 100.0 + 0.5)));
#else
const float gfGroundFogPhaseCacheSignature = 0.0;
#endif
const float GF_SKYVIEW_CACHE_SIGNATURE = gfStarSignature + 9.0
                                       + gfGroundFogCacheSignature
                                       + gfGroundFogPhaseCacheSignature;

// q = cos(phi) / (1 + abs(sin(phi))). Uniform q resolves both the
// solar and anti-solar lobes without a large last step near the moon.
// Folded U runs from sun to anti-sun.
vec2 gfSkyAzimuth(float u)
{
    float t = u;

    float q = 1.0 - 2.0*t;
    return vec2(2.0*q, 1.0 - q*q) / (1.0 + q*q);
}

float gfSkyAzimuthU(vec2 horizontal, float radius)
{
    // The same ratio works on an unnormalized projection. Choose the
    // solar meridian at the poles, where azimuth is undefined.
    float q = radius > 1e-8 ? horizontal.x / (radius + abs(horizontal.y)) : 1.0;
    float t = clamp(0.5 - 0.5*q, 0.0, 1.0);
    return t;
}
const float GF_SKYVIEW_SUN_THRESHOLD = radians(0.10);
const float GF_SKYVIEW_TWILIGHT_THRESHOLD = radians(0.02);
const float GF_SKYVIEW_HORIZON_THRESHOLD = radians(0.02);

vec2 gfSkyViewTexelToUnit(ivec2 xy)
{
    float u = float(xy.x) / float(GF_SKYVIEW_SIZE.x - 1);
    return vec2(u, float(xy.y) / float(GF_SKYVIEW_SIZE.y - 1));
}

// Continuous texel position for both hardware and manual bilinear filtering.
vec2 gfSkyViewTexelPosition(vec2 uv)
{
    float x = uv.x * float(GF_SKYVIEW_SIZE.x - 1);
    return vec2(x, uv.y * float(GF_SKYVIEW_SIZE.y - 1));
}

void gfSkyViewBasis(out vec3 up, out vec3 forward, out vec3 right)
{
    vec3 radial = -earth_core_position;
    float r = length(radial);
    up = r > 1e-9 ? radial / r : vec3(0.0, 1.0, 0.0);

    // A solar-relative azimuth avoids the 2PI seam and resolves more of the
    // sun / anti-sun gradient.  At the zenith/nadir sun, azimuth is arbitrary;
    // use a stable world tangent reference in that degenerate case.
    forward = sun_world - up * dot(sun_world, up);
    if (dot(forward, forward) < 1e-10)
    {
        forward = vec3(0.0, 0.0, 1.0) - up * up.z;
        if (dot(forward, forward) < 1e-10)
            forward = vec3(1.0, 0.0, 0.0) - up * up.x;
    }
    forward = normalize(forward);
    right = normalize(cross(up, forward));
}

// Angles measured from nadir: solid limb, then outer limit of sky.
// atan avoids loss of precision for small distant planets.
vec2 gfSkyNadirLimits()
{
    float r = max(gfCameraRadius, MC_r);
    float limb = atan(MC_r, sqrt(max(0.0, (r-MC_r)*(r+MC_r))));
    float outer = r < MC_ar ? PI :
        atan(MC_ar, sqrt(max(0.0, (r-MC_ar)*(r+MC_ar))));
    return vec2(limb, outer);
}

vec3 gfSkyMappedRay(vec2 uv, vec2 limits, vec3 up, vec3 forward, vec3 right)
{
    vec2 p = clamp(uv, 0.0, 1.0);
    float t = 2.0*p.y - 1.0;
    float angle = mix(limits.x, t < 0.0 ? limits.y : 0.0, t*t);
    if (angle >= PI) return up;
    vec2 az = gfSkyAzimuth(p.x);
    vec3 tangent = normalize(az.x*forward + az.y*right);
    if (angle < 0.2)
    {
        // Avoid absolute trig error exceeding a texel at a distant limb.
        float q = angle*angle;
        float sn = angle*(1.0 - q*(1.0/6.0 - q*(1.0/120.0 - q/5040.0)));
        return sn*tangent - sqrt(1.0-sn*sn)*up;
    }
    return -cos(angle)*up + sin(angle)*tangent;
}

vec3 gfSkyViewUVToDirection(vec2 uv)
{
    vec3 up, forward, right;
    gfSkyViewBasis(up, forward, right);

    return gfSkyMappedRay(uv, gfSkyNadirLimits(), up, forward, right);
}

// Negative v denotes a ray that misses the atmosphere.
vec2 gfSkyMappedUV(vec3 direction, vec2 limits)
{
    vec3 up, forward, right;
#ifdef GF_VIEW_BASIS_INPUT
    up = gfViewUp;
    forward = gfViewForward;
    right = gfViewRight;
#else
    gfSkyViewBasis(up, forward, right);
#endif
    vec3 dir = normalize(direction);
    float cosTheta = clamp(dot(dir, up), -1.0, 1.0);
    vec3 horizontal = dir - cosTheta * up;
    float radial = length(horizontal);
    float u = gfSkyAzimuthU(vec2(dot(horizontal, forward), dot(horizontal, right)), radial);
    // A narrow distant limb amplifies absolute atan2 errors after sqrt.
    float angle;
    if (cosTheta < -0.98)
    {
        float x = radial / (-cosTheta);
        float q = x*x;
        angle = x * (1.0 - q*(1.0/3.0 - q*(1.0/5.0 - q*(1.0/7.0 - q/9.0))));
    }
    else
        angle = atan(radial, -cosTheta);
    // A transformed outer tangent can round a few ulps into space.
    // Clamp that fringe to row zero, but reject actual vacuum rays.
    if (angle > limits.y * (1.0 + 1e-6)) return vec2(u, -1.0);
    float delta = angle - limits.x;
    float span = delta > 0.0 ? limits.y - limits.x : limits.x;
    float v = 0.5 - 0.5 * sign(delta) * sqrt(clamp(abs(delta) / max(span, 1e-9), 0.0, 1.0));
    return vec2(u, v);
}

// Space scattering RGB uses two independent rows at the solid limb.
// Only the scattering texture uses this mapping; the ocean and ground-fog
// images retain their original UVs and allocation. Cosine easing adds
// resolution at BOTH the outer atmosphere tangent and solid planet limb.
vec2 gfSpaceSkyScatteringBakeUV(ivec2 xy, vec2 originalUV)
{
    int halfRows = GF_SKYVIEW_SIZE.y / 2;
    if (xy.y < halfRows) {
        float t = 1.0 - float(xy.y) / float(halfRows - 1);
        float distanceFromLimb = max(sin(0.5 * PI * t), 0.01);
        return vec2(originalUV.x, 0.5 - 0.5 * distanceFromLimb);
    }
    float t = float(xy.y - halfRows) / float(halfRows - 1);
    return vec2(originalUV.x, 0.5 + 0.5 * max(t, 0.002));
}

vec2 gfSpaceSkyScatteringTexelPosition(vec2 uv)
{
    vec2 pos = gfSkyViewTexelPosition(uv);
    float halfRows = float(GF_SKYVIEW_SIZE.y / 2);
    if (uv.y < 0.5) {
        float t = asin(clamp(1.0 - 2.0 * uv.y, 0.0, 1.0)) * (2.0 / PI);
        pos.y = (1.0 - t) * (halfRows - 1.0);
    } else {
        pos.y = halfRows + (2.0 * uv.y - 1.0) * (halfRows - 1.0);
    }
    return pos;
}

vec2 gfCachedSkyUV(vec3 direction)
{
    // Reuse the baked horizon below the atmosphere. In space lock the
    // normalized ring to the current silhouettes even between refreshes.
    vec2 limits;
    if (gfCameraRadius >= MC_ar)
        limits = gfSkyNadirLimits();
    else
        limits = vec2(PI - texelFetch(colortex13, ivec2(2, 0), 0).a, PI);
    return gfSkyMappedUV(direction, limits);
}

#ifdef GF_READ_GROUND_FOG_VIEW
layout(rgba32f) uniform readonly image2D gfGroundFogSkyView;
vec4 gfReadGroundFogSkyView(vec3 direction)
{
    vec2 uv = gfCachedSkyUV(direction);
    if (uv.y < 0.0) return vec4(0.0, 0.0, 0.0, 1.0);

    vec2 pos = clamp(gfSkyViewTexelPosition(uv), vec2(0.0),
                     vec2(GF_SKYVIEW_SIZE - 1));
    ivec2 lo = ivec2(pos);
    ivec2 hi = min(lo + 1, GF_SKYVIEW_SIZE - 1);
    vec2 f = fract(pos);
    return mix(mix(imageLoad(gfGroundFogSkyView, lo),
                   imageLoad(gfGroundFogSkyView, ivec2(hi.x, lo.y)), f.x),
               mix(imageLoad(gfGroundFogSkyView, ivec2(lo.x, hi.y)),
                   imageLoad(gfGroundFogSkyView, hi), f.x), f.y);
}
#endif

#ifdef GF_READ_OCEAN_VIEW
layout(rgba32f) uniform readonly image2D gfOceanView;
vec4 gfReadOceanView(vec3 dir)
{
    // V=0.5 lies between sky rows 49 and 50. Clamp the half-texel
    // at the limb instead of stretching the entire lower hemisphere.
    vec2 pos = gfSkyViewTexelPosition(gfCachedSkyUV(dir));
    pos.y -= float(GF_OCEAN_SIZE.y);
    pos = clamp(pos, vec2(0.0), vec2(GF_OCEAN_SIZE - 1));
    ivec2 lo = ivec2(pos);
    ivec2 hi = min(lo + 1, GF_OCEAN_SIZE - 1);
    vec2 f = fract(pos);
    return mix(mix(imageLoad(gfOceanView, lo), imageLoad(gfOceanView, ivec2(hi.x,lo.y)), f.x),
               mix(imageLoad(gfOceanView, ivec2(lo.x,hi.y)), imageLoad(gfOceanView, hi), f.x), f.y);
}
#endif

// Sample the scattering baked by deferred1. Explicit LOD is required in
// divergent ray paths. The alpha channel holds metadata, not radiance.
#ifdef GF_READ_GROUND_FOG_VIEW
layout(rgba32f) uniform readonly image2D gfLowAirView;
vec3 gfReadLowAir(vec2 texel)
{
    vec2 pos = clamp(texel, vec2(0.0), vec2(GF_SKYVIEW_SIZE - 1));
    ivec2 lo = ivec2(pos), hi = min(lo + 1, GF_SKYVIEW_SIZE - 1);
    vec2 f = fract(pos);
    return mix(mix(imageLoad(gfLowAirView,lo).rgb, imageLoad(gfLowAirView,ivec2(hi.x,lo.y)).rgb,f.x),
               mix(imageLoad(gfLowAirView,ivec2(lo.x,hi.y)).rgb, imageLoad(gfLowAirView,hi).rgb,f.x),f.y);
}
#endif
vec3 gfSampleSkyViewScatteringClass(vec3 direction, int groundClass, vec3 fogT)
{
    vec2 uv = gfCachedSkyUV(direction);
    if (uv.y < 0.0)
    {
#ifdef AIRGLOW
        return airglow(vec3(0.0), direction);
#else
        return vec3(0.0);
#endif
    }
    vec2 texel = gfCameraRadius >= MC_ar
        ? gfSpaceSkyScatteringTexelPosition(uv)
        : gfSkyViewTexelPosition(uv);
    // The precise planet intersection owns classification at the limb.
    // A rounded 32-bit direction must not select the opposite LUT half.
    if (gfCameraRadius >= MC_ar && groundClass >= 0) {
        float split = float(GF_SKYVIEW_SIZE.y / 2);
        texel.y = groundClass == 1 ? max(texel.y, split)
                                   : min(texel.y, split - 1.0);
    }
    vec2 texUV = (texel + 0.5) / vec2(GF_SKYVIEW_SIZE);
    vec3 radiance = textureLod(colortex13, texUV, 0.0).rgb;
#ifdef GF_READ_GROUND_FOG_VIEW
    if (any(lessThan(fogT, vec3(1.0))))
        radiance -= min(radiance, gfReadLowAir(texel)) * (1.0 - fogT);
#endif
#ifdef AIRGLOW
    if (gfUseDirectAirglow(gfCameraRadius - MC_r))
        radiance += airglow(vec3(0.0), direction);
#endif
    return radiance;
}

vec3 gfSampleSkyViewScattering(vec3 direction)
{
    return gfSampleSkyViewScatteringClass(direction, -1, vec3(1.0));
}

// Keep the original API for code paths that want current-height mapping.
vec2 gfSkyViewDirectionToUV(vec3 direction)
{
    return gfSkyMappedUV(direction, gfSkyNadirLimits());
}

#endif

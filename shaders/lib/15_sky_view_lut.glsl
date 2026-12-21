#ifndef GRAFUN_SKYVIEW_SCATTERING_ONLY_GLSL
#define GRAFUN_SKYVIEW_SCATTERING_ONLY_GLSL

// Hillaire 2020 Sky-View LUT parameterization (scattering and low-altitude airglow).
// X: one solar half-plane, or two independently lit halves for the star field.
// Y: quadratic angular mapping on each side of the geometric ground horizon.
//    Half the texels represent directions above the horizon, half below.
// Match the paired allocations in shaders.properties.
const int GF_SKY_SIDE_WIDTH = 200;
#ifdef GF_STAR_SCATTERING
const ivec2 GF_SKYVIEW_SIZE = ivec2(2 * GF_SKY_SIDE_WIDTH, 100);
#else
const ivec2 GF_SKYVIEW_SIZE = ivec2(GF_SKY_SIDE_WIDTH, 100);
#endif
const ivec2 GF_OCEAN_SIZE = ivec2(GF_SKYVIEW_SIZE.x, GF_SKYVIEW_SIZE.y / 2);

// Deferred1 reads colortex13 (previous frame main) and writes to its alt
// buffer; Iris flips the buffers after the pass.  We store cache metadata in
// the alpha channel of a few LUT texels, leaving all RGB scattering intact.
// Texel (x,0) alpha: 0=signature, 1=solar zenith, 2=horizon zenith,
//                    3=camera altitude, 4=moon integration state.
#ifdef AIRGLOW
const float gfSkyBaseSignature = 2036.0;
// Camera altitude in world units, independent of emission layer heights.
float gfDirectAirglowWeight(float altitude)
{
    return smoothstep(95000.0, 105000.0, altitude * earth_factor);
}
#else
const float gfSkyBaseSignature = 2035.0;
#endif
#ifdef GF_STAR_SCATTERING
#ifdef GF_STAR_MULTISCATTERING
const float GF_SKYVIEW_CACHE_SIGNATURE = gfSkyBaseSignature + 12.0;
#else
const float GF_SKYVIEW_CACHE_SIGNATURE = gfSkyBaseSignature + 10.0;
#endif
#else
const float GF_SKYVIEW_CACHE_SIGNATURE = gfSkyBaseSignature;
#endif

// q = cos(phi) / (1 + abs(sin(phi))). Uniform q resolves both the
// solar and anti-solar lobes without a large last step near the moon.
// Folded U runs from sun to anti-sun. Full U runs from -pi to +pi.
vec2 gfSkyAzimuth(float u)
{
#ifdef GF_STAR_SCATTERING
    float t = abs(2.0*u - 1.0);
    float side = u < 0.5 ? -1.0 : 1.0;
#else
    float t = u;
    float side = 1.0;
#endif
    float q = 1.0 - 2.0*t;
    return vec2(2.0*q, side*(1.0 - q*q)) / (1.0 + q*q);
}

float gfSkyAzimuthU(vec2 horizontal, float radius)
{
    // The same ratio works on an unnormalized projection. Choose the
    // solar meridian at the poles, where azimuth is undefined.
    float q = radius > 1e-8 ? horizontal.x / (radius + abs(horizontal.y)) : 1.0;
    float t = clamp(0.5 - 0.5*q, 0.0, 1.0);
#ifdef GF_STAR_SCATTERING
    return 0.5 + (horizontal.y < 0.0 ? -0.5 : 0.5)*t;
#else
    return t;
#endif
}
const float GF_SKYVIEW_SUN_THRESHOLD = radians(0.10);
const float GF_SKYVIEW_TWILIGHT_THRESHOLD = radians(0.02);
const float GF_SKYVIEW_HORIZON_THRESHOLD = radians(0.02);

// Both halves include their endpoints. In full mode columns 199 and 200
// both point toward the sun and columns 0 and 399 meet at the anti-sun.
// This keeps exactly the same rays per side when switching modes.
vec2 gfSkyViewTexelToUnit(ivec2 xy)
{
#ifdef GF_STAR_SCATTERING
    int x = xy.x < GF_SKY_SIDE_WIDTH ? xy.x : xy.x - 1;
    float u = float(x) / float(GF_SKYVIEW_SIZE.x - 2);
#else
    float u = float(xy.x) / float(GF_SKYVIEW_SIZE.x - 1);
#endif
    return vec2(u, float(xy.y) / float(GF_SKYVIEW_SIZE.y - 1));
}

// Continuous texel position for both hardware and manual bilinear filtering.
vec2 gfSkyViewTexelPosition(vec2 uv)
{
#ifdef GF_STAR_SCATTERING
    float x = uv.x * float(GF_SKYVIEW_SIZE.x - 2) + step(0.5, uv.x);
#else
    float x = uv.x * float(GF_SKYVIEW_SIZE.x - 1);
#endif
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
    gfSkyViewBasis(up, forward, right);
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

#ifdef GF_READ_OCEAN_VIEW
layout(rgba32f) uniform readonly image2D gfOceanView;
vec3 gfReadOceanView(vec3 dir)
{
    // V=0.5 lies between sky rows 49 and 50. Clamp the half-texel
    // at the limb instead of stretching the entire lower hemisphere.
    vec2 pos = gfSkyViewTexelPosition(gfCachedSkyUV(dir));
    pos.y -= float(GF_OCEAN_SIZE.y);
    pos = clamp(pos, vec2(0.0), vec2(GF_OCEAN_SIZE - 1));
    ivec2 lo = ivec2(pos);
    ivec2 hi = min(lo + 1, GF_OCEAN_SIZE - 1);
    vec2 f = fract(pos);
    return mix(mix(imageLoad(gfOceanView, lo).rgb, imageLoad(gfOceanView, ivec2(hi.x,lo.y)).rgb, f.x),
               mix(imageLoad(gfOceanView, ivec2(lo.x,hi.y)).rgb, imageLoad(gfOceanView, hi).rgb, f.x), f.y);
}
#endif

// Sample the scattering baked by deferred1. Explicit LOD is required in
// divergent ray paths. The alpha channel holds metadata, not radiance.
vec3 gfSampleSkyViewScattering(vec3 direction)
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
    vec2 texUV = (gfSkyViewTexelPosition(uv) + 0.5) / vec2(GF_SKYVIEW_SIZE);
    vec3 radiance = textureLod(colortex13, texUV, 0.0).rgb;
#ifdef AIRGLOW
    float directWeight = gfDirectAirglowWeight(gfCameraRadius - MC_r);
    if (directWeight > 0.0)
        radiance += directWeight * airglow(vec3(0.0), direction);
#endif
    return radiance;
}

// Keep the original API for code paths that want current-height mapping.
vec2 gfSkyViewDirectionToUV(vec3 direction)
{
    return gfSkyMappedUV(direction, gfSkyNadirLimits());
}

#endif

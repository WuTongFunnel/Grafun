#ifndef GRAFUN_WATER_SHADOW_QUERY_GLSL
#define GRAFUN_WATER_SHADOW_QUERY_GLSL

#include "/lib/water_shadow_space.glsl"
#define GRAFUN_WATER_QUERY
#include "/lib/water_shadow_layers.glsl"
#undef GRAFUN_WATER_QUERY

struct GfWaterRay {
    vec3 toLight;
    vec3 entryPos;
    vec4 airClip;
    float path;
    float visibility;
    bool fallbackSea;
};

// Plane-based receiver classification. Positions in the lighting pipeline are camera-relative.
bool gfWaterReceiverBelowSeaLevel(vec3 p)
{
    return (p.y + cameraPosition.y) < float(SEA_LEVEL_Y);
}

// The custom atlas stores depth only. All geometry and errors below are
// expressed in the refracted light frame, with +Z pointing toward the light.
struct GfWaterShadowTest {
    vec2 plane;
    float depth;
    GfShadowReceiver receiver;
#if GF_SHADOW_BIAS_TYPE == 0
    vec2 slope;
    float bias;
#endif
};

#if GF_SHADOW_BIAS_TYPE == 1
float gfWaterBlockerAt(ivec2 p)
{
    if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, ivec2(shadowMapResolution))))
        return 1.0;
    return gfWaterDepthAt(gfWaterBlockerPixel(p));
}

// Reconstruct the caster in this atlas, never from the unrelated air texel.
vec3 gfWaterCasterTangent(ivec2 p, ivec2 axis, vec2 xy, float z)
{
    float a = gfWaterBlockerAt(p - axis);
    float b = gfWaterBlockerAt(p + axis);
    if (a >= 1.0 && b >= 1.0) return vec3(0.0);
    bool left = b >= 1.0 || (a < 1.0 && abs(a - z) < abs(b - z));
    vec2 neighbor;
    if (!gfWaterTexelPlane(left ? p - axis : p + axis, neighbor)) return vec3(0.0);
    return vec3((neighbor - xy) * shadowDistance, (z - (left ? a : b)) * (2.0 * gfWaterZExtent));
}
#endif

float gfWaterVisibility(ivec2 pixel, vec2 tapPlane, float surface, GfWaterShadowTest test)
{
    float blocker = gfWaterDepthAt(gfWaterBlockerPixel(pixel));
    // The air segment owns everything above this water surface.
    if (blocker <= surface || blocker >= 1.0) return 1.0;
#if GF_SHADOW_BIAS_TYPE == 2
    if (!test.receiver.surface)
        return gfShadowDepthVisible(test.depth, blocker, gfShadowDepthUnit);
#endif
    vec2 offset = tapPlane - test.plane;
#if GF_SHADOW_BIAS_TYPE == 0
    return gfShadowDepthVisible(test.depth + dot(offset, test.slope), blocker, test.bias);
#else
    vec3 delta = vec3(offset * shadowDistance, (test.depth - blocker) * (2.0 * gfWaterZExtent));
    float depthError = gfShadowDepthUnit * (2.0 * gfWaterZExtent);
#if GF_SHADOW_BIAS_TYPE == 1
    vec3 dx = gfWaterCasterTangent(pixel, ivec2(1,0), tapPlane, blocker);
    vec3 dy = gfWaterCasterTangent(pixel, ivec2(0,1), tapPlane, blocker);
    vec3 n = gfFitCasterPlane(delta, dx, dy, depthError);
    const bool fitted = true;
#else
    vec3 n = test.receiver.normal;
    const bool fitted = false;
#endif
    return float(gfPlaneVisible(delta, n, test.receiver, depthError, fitted, gfShadowInfinite));
#endif
}

bool gfWaterRayAtWithFrame(vec3 p, GfShadowReceiver receiver, vec3 activeLight,
                            mat3 frame, out GfWaterRay ray)
{
    if (activeLight.y <= 0.0) return false;
    vec2 plane = gfWaterShadowPlane(frame, p);
    bool inMap = all(lessThan(abs(plane), vec2(1.0)));
    vec2 pixel = gfWaterShadowPixel(plane);
    ivec2 center = clamp(ivec2(floor(pixel)), ivec2(0), ivec2(shadowMapResolution - 1));
    ivec2 waterOffset = gfWaterSurfaceOffset(frameCounter);
    float surface = inMap ? gfWaterDepthAt(center + waterOffset) : 1.0;
    vec2 centerPlane;
    float depth = gfWaterClipZ(frame, p) * 0.5 + 0.5;
    ray.toLight = frame[2];
    ray.fallbackSea = !(surface < 1.0) || !gfWaterTexelPlane(center, centerPlane);
    if (ray.fallbackSea) {
        // A missing water mesh replaces only the interface. The blocker
        // layer and selected bias method still apply below sea level.
        float dy = float(SEA_LEVEL_Y) - cameraPosition.y - p.y;
        if (dy <= 0.0) return false;
        ray.path = dy / ray.toLight.y;
    } else {
        if (depth <= 0.0 || depth >= 1.0) return false;
        float dy = gfWaterHeightDelta(ray.toLight, centerPlane - plane, surface - depth);
        if (dy <= 0.005) return false;
        ray.path = dy / ray.toLight.y;
    }
    ray.entryPos = p + ray.toLight * ray.path;
    ray.airClip = shadowProjection * (shadowModelView * vec4(ray.entryPos, 1.0));
    ray.visibility = 1.0;
    if (!inMap) return true;
    if (ray.fallbackSea) {
        surface = gfWaterClipZ(frame, ray.entryPos) * 0.5 + 0.5;
        if (!gfWaterTexelPlane(center, centerPlane)) return true;
    } else if (ray.airClip.w <= 0.0 ||
               any(greaterThanEqual(abs(distortShadowClipPos(ray.airClip.xyz)), vec3(ray.airClip.w)))) {
        return false;
    }

    vec2 flatSlope = vec2(-ray.toLight.x, ray.toLight.z) *
                     (shadowDistance / (2.0 * gfWaterZExtent * ray.toLight.y));
    GfWaterShadowTest test;
    test.plane = plane;
    test.depth = depth;
    test.receiver = gfReceiverInFrame(receiver, transpose(frame));
#if GF_SHADOW_BIAS_TYPE == 0
    test.bias = receiver.surface ? 0.012 / (2.0 * gfWaterZExtent * ray.toLight.y) : gfShadowDepthUnit;
    test.slope = receiver.surface ? flatSlope : vec2(0.0);
    if (receiver.surface && !ray.fallbackSea) {
        vec3 n = receiver.normal * frame;
        test.slope = abs(n.z) > 0.025
            ? n.xy * (shadowDistance / (n.z * 2.0 * gfWaterZExtent)) : vec2(0.0);
    }
#endif
    if (!receiver.surface || float(SHADOW_RADIUS) == 0.0) {
        float entry = ray.fallbackSea ? surface + dot(centerPlane - plane, flatSlope) : surface;
        ray.visibility = gfWaterVisibility(center, centerPlane, entry, test);
        return true;
    }

    vec2 uv = pixel / gfWaterShadowPixels;
    float sum = 0.0;
    GF_SHADOW_PCF_FOR_EACH(uv, ivec2(shadowMapResolution), tap, weight,
        vec2 tapPlane;
        float visibility = 1.0;
        if (all(greaterThanEqual(tap, ivec2(0))) && gfWaterTexelPlane(tap, tapPlane)) {
            if (ray.fallbackSea) {
                float entry = surface + dot(tapPlane - plane, flatSlope);
                visibility = gfWaterVisibility(tap, tapPlane, entry, test);
            } else {
                float entry = all(equal(tap, center)) ? surface : gfWaterDepthAt(tap + waterOffset);
                if (entry < 1.0 &&
                    abs(gfWaterHeightDelta(ray.toLight, tapPlane - centerPlane, entry - surface)) <= 0.2)
                    visibility = gfWaterVisibility(tap, tapPlane, entry, test);
            }
        }
        sum += weight * visibility
    )
    ray.visibility = sum / float(gfShadowPcfTapCount());
    return true;
}

bool gfWaterRayAt(vec3 p, GfShadowReceiver receiver, vec3 activeLight, out GfWaterRay ray)
{
    return gfWaterRayAtWithFrame(p, receiver, activeLight, gfWaterShadowFrame(activeLight), ray);
}

#endif // GRAFUN_WATER_SHADOW_QUERY_GLSL

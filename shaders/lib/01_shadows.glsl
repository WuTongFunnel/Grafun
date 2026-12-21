#include "/lib/shadow_projection.glsl"

// A real surface has a normal and may carry camera depth reconstruction error.
// A lens or volume sample has neither and never supplies a receiving plane.
struct GfShadowReceiver {
    vec3 normal;
    vec3 cameraError;
    bool surface;
};

GfShadowReceiver gfPointReceiver()
{
    return GfShadowReceiver(vec3(0.0), vec3(0.0), false);
}

// One normalized D24 step. This also bounds a float depth step in [0, 1).
const float gfShadowDepthUnit = 1.0 / 16777215.0;
const float gfCpdbCameraFactor = 1.5;

GfShadowReceiver gfScreenReceiver(vec3 viewPos, float invProjW, vec3 worldNormal)
{
    vec3 error = vec3(0.0);
    float relativeError = 2.0 * gfShadowDepthUnit * abs(viewPos.z * invProjW);
    error = (mat3(gbufferModelViewInverse) * viewPos) * (gfCpdbCameraFactor * relativeError);
    return GfShadowReceiver(worldNormal, error, true);
}

// Surface inputs start in world space. Rotate once before any PCF taps.
GfShadowReceiver gfReceiverInFrame(GfShadowReceiver receiver, mat3 worldToLight)
{
#if GF_SHADOW_BIAS_TYPE != 0
    if (receiver.surface) {
        receiver.cameraError = worldToLight * receiver.cameraError;
#if GF_SHADOW_BIAS_TYPE == 2
        receiver.normal = worldToLight * receiver.normal;
#endif
    }
#endif
    return receiver;
}

float gfShadowDepthRange()
{
    return 2.0 * abs(shadowProjectionInverse[2][2]) / gfShadowDepthScale;
}

bool gfShadowCoordInside(vec3 shadowScreenPos)
{
  return all(greaterThanEqual(shadowScreenPos, vec3(0.0))) &&
         all(lessThanEqual(shadowScreenPos, vec3(1.0)));
}

// Shared midpoint grid in post-warp UV space for both orthographic maps.
float gfShadowPcfOffset(int index)
{
  return (float(index) + 0.5) *
      (float(SHADOW_RADIUS) / (float(SHADOW_RANGE) * float(shadowMapResolution)));
}

int gfShadowPcfTapCount()
{
  return SHADOW_RANGE * SHADOW_RANGE * 4;
}

#if GF_SHADOW_BIAS_TYPE != 0
#include "/lib/cpdb.glsl"
#endif
#if GF_SHADOW_BIAS_TYPE != 1
float gfShadowDepthVisible(float receiverDepth, float blockerDepth, float bias)
{
    return step(receiverDepth - bias, blockerDepth);
}

vec3 gfDepthTap(ivec2 p, float depth, float front)
{
    if (gfShadowDepthVisible(depth, front, 0.0) > 0.5) return vec3(1.0);
    float solid = texelFetch(shadowtex1, p, 0).r;
    if (gfShadowDepthVisible(depth, solid, 0.0) < 0.5) return vec3(0.0);
    vec4 tint = texelFetch(shadowcolor0, p, 0);
    return tint.a > 0.75 ? vec3(1.0) : pow(tint.rgb, vec3(2.2));
}
#endif

const float gfShadowInfinite = 1e30;

// XY is the depth gradient per texel, ZW corrects for radial stretching.
vec3 gfShadowTap(ivec2 p, ivec2 size, vec3 clip, GfShadowReceiver receiver, vec4 gradient)
{
    if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) return vec3(1.0);
    float front = texelFetch(shadowtex0, p, 0).r;
#if GF_SHADOW_BIAS_TYPE == 0
    vec2 offset = vec2(p) - clip.xy;
    // First-order expansion of the radial scale 1 / (1 - t).
    float t = dot(gradient.zw, offset);
    float dz = dot(gradient.xy, offset) * (1.0 + t);
    return gfDepthTap(p, clip.z + dz, front);
#else
    vec2 xy;
    if (front >= 1.0 || !gfShadowTexelXY(p, size, xy)) return vec3(1.0);
    float solid = texelFetch(shadowtex1, p, 0).r;
    bool transparent = front < solid;
    if (gfAirPlaneVisible(p, size, xy, front, clip, receiver, transparent, gfShadowInfinite))
        return vec3(1.0);
    if (!transparent) return vec3(0.0);
    if (solid < 1.0 && !gfAirPlaneVisible(p, size, xy, solid, clip, receiver, false, gfShadowInfinite))
        return vec3(0.0);
    vec4 tint = texelFetch(shadowcolor0, p, 0);
    return tint.a > 0.75 ? vec3(1.0) : pow(tint.rgb, vec3(2.2));
#endif
}

// Limit the opaque query to the underwater part of a refracted beam.
// The separate exit query already accounts for the air and transparent layers.
bool gfSolidSegmentVisible(vec4 clip, float verticalScale, float height)
{
    if (height <= 0.0 || verticalScale <= 0.0 || clip.w <= 0.0) return true;
    vec3 uvz = distortShadowClipPos(clip.xyz) * (0.5 / clip.w) + 0.5;
    if (!gfShadowCoordInside(uvz)) return true;
    ivec2 size = textureSize(shadowtex1, 0);
    ivec2 p = min(ivec2(uvz.xy * vec2(size)), size - 1);
    float z = texelFetch(shadowtex1, p, 0).r;
    if (z >= 1.0) return true;
#if GF_SHADOW_BIAS_TYPE != 1
    return gfShadowDepthVisible(uvz.z, z, gfShadowDepthUnit) > 0.5 ||
           (uvz.z - z) * verticalScale >= height;
#else
    vec2 xy;
    if (!gfShadowTexelXY(p, size, xy)) return true;
    float maxDistance = height * gfShadowDepthRange() / verticalScale;
    return gfAirPlaneVisible(p, size, xy, z, clip.xyz / clip.w,
                             gfPointReceiver(), false, maxDistance);
#endif
}

// Multiple nearest PCF taps can address the same texel. Evaluate each run
// once while retaining its full weight in Grafun's original midpoint grid.
int gfShadowPixel(float center, int i, int size)
{
    float uv = center + gfShadowPcfOffset(i);
    if (uv < 0.0 || uv > 1.0) return -1;
    return min(int(uv * float(size)), size - 1);
}

int gfShadowRun(float center, int i, int size, out int pixel)
{
    pixel = gfShadowPixel(center, i, size);
    int end = i + 1;
    while (end < SHADOW_RANGE && gfShadowPixel(center, end, size) == pixel) ++end;
    return end - i;
}

// Both maps reuse a texel's result, including any depth-derived caster plane.
#define GF_SHADOW_PCF_FOR_EACH(centerUV, dimensions, tap, weight, body) \
    for (int gfJ = -SHADOW_RANGE; gfJ < SHADOW_RANGE; ) { \
        int gfY; \
        int gfNy = gfShadowRun((centerUV).y, gfJ, (dimensions).y, gfY); \
        for (int gfI = -SHADOW_RANGE; gfI < SHADOW_RANGE; ) { \
            int gfX; \
            int gfNx = gfShadowRun((centerUV).x, gfI, (dimensions).x, gfX); \
            ivec2 tap = ivec2(gfX, gfY); \
            float weight = float(gfNx * gfNy); \
            body; \
            gfI += gfNx; \
        } \
        gfJ += gfNy; \
    }

#if GF_SHADOW_BIAS_TYPE == 0
// Differentiate the inverse radial warp once per receiver. The radial
// direction stretches faster than the tangential direction away from center.
vec4 gfStandardGradient(vec2 xy, GfShadowReceiver receiver, ivec2 size, bool filtered, inout float depth)
{
    vec3 n = mat3(shadowModelView) * receiver.normal;
    float nz = max(abs(n.z), 0.05);
    vec2 slope = -n.xy * sign(n.z) / nz;
    float r = length(xy);
    float d = (1.0 - gfShadowWarp) + gfShadowWarp * r;
    vec2 g = slope * vec2(shadowProjectionInverse[0][0], shadowProjectionInverse[1][1]);
    vec2 radial = (xy / max(r, 1e-7)) * (gfShadowWarp / (1.0 - gfShadowWarp));
    g += radial * dot(g, xy);
    vec2 gradient = g * (d * gfShadowDepthScale / shadowProjectionInverse[2][2]) / vec2(size);
    float camera = abs(dot(receiver.normal, receiver.cameraError)) / nz;
    // Bound transverse warp curvature over the filter footprint. Keep a
    // small allowance for interpolation across warped block triangles.
    float radius = filtered ? float(SHADOW_RADIUS) : 0.0;
    float reach = 0.5 + radius * (1.0 - 0.5 / float(SHADOW_RANGE));
    float span = 2.0 * d * reach / float(size.x);
    float curvature = span * span * (gfShadowWarp / (1.0 - gfShadowWarp))
                    * abs(shadowProjectionInverse[0][0]);
    // Limit separation to 1/8 block even at low resolution or grazing angles.
    float residual = max(0.010, curvature) * length(slope);
    depth -= 1.5 * gfShadowDepthUnit + min(camera + residual, 0.125) / gfShadowDepthRange();
    return vec4(gradient, radial * (2.0 * d) / vec2(size));
}
#endif

// Shared air-map dispatch.
// Unfiltered queries keep a single tap for every volume step or secondary hit.
vec3 gfReceiverShadow(vec4 clip, GfShadowReceiver receiver, bool filtered)
{
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 center = distortShadowClipPos(clip.xyz) * (0.5 / clip.w) + 0.5;
    if (!gfShadowCoordInside(center)) return vec3(1.0);
    ivec2 size = textureSize(shadowtex0, 0);
    vec4 gradient = vec4(0.0);
#if GF_SHADOW_BIAS_TYPE == 0
    vec3 reference = vec3(center.xy * vec2(size) - 0.5, center.z);
    // A free point has no self-shadowing surface. A mesh bias could skip
    // nearby walls at the lens or above a refracted water entry.
    if (receiver.surface) gradient = gfStandardGradient(clip.xy / clip.w, receiver, size, filtered, reference.z);
    else reference.z -= gfShadowDepthUnit;
#else
    vec3 reference = clip.xyz / clip.w;
    receiver = gfReceiverInFrame(receiver, mat3(shadowModelView));
#endif
    if (!filtered || float(SHADOW_RADIUS) == 0.0) {
        ivec2 p = min(ivec2(center.xy * vec2(size)), size - 1);
        return gfShadowTap(p, size, reference, receiver, gradient);
    }
    vec3 sum = vec3(0.0);
    GF_SHADOW_PCF_FOR_EACH(center.xy, size, tap, weight,
        sum += weight * gfShadowTap(tap, size, reference, receiver, gradient)
    )
    return sum / float(gfShadowPcfTapCount());
}

vec3 gfPointShadow(vec4 clip, bool filtered)
{
    return gfReceiverShadow(clip, gfPointReceiver(), filtered);
}

// Fog has no receiver plane. Only CPDB can use a caster plane here.
vec3 gfFogShadow(vec4 clip)
{
#if GF_SHADOW_BIAS_TYPE == 2
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 uvz = distortShadowClipPos(clip.xyz) * (0.5 / clip.w) + 0.5;
    if (!gfShadowCoordInside(uvz)) return vec3(1.0);
    ivec2 size = textureSize(shadowtex0, 0);
    ivec2 p = min(ivec2(uvz.xy * vec2(size)), size - 1);
    return gfDepthTap(p, uvz.z - gfShadowDepthUnit, texelFetch(shadowtex0, p, 0).r);
#else
    return gfPointShadow(clip, false);
#endif
}

// Return the light-ray exit distance only if the forward ray hits the head.
float gfHeadExitDistance(vec3 viewOrigin)
{
    // View-aligned approximation of the standing Java player, including
    // the skin's outer layer. The eyes sit slightly below the head center.
    const float modelPixel = 0.9375 / 16.0;
    const float halfWidth = 4.5 * modelPixel;
    const float centerY = 28.0 * modelPixel - 1.62;
    vec3 light = normalize(shadowLightPosition);
    vec3 offset = vec3(0.0, centerY, 0.0) - viewOrigin;
    vec3 invDir = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(light, vec3(0.0)))
                / max(abs(light), vec3(1e-6));
    vec3 a = (offset - halfWidth) * invDir;
    vec3 b = (offset + halfWidth) * invDir;
    vec3 lo = min(a, b), hi = max(a, b);
    float enter = max(max(lo.x, lo.y), max(lo.z, 0.0));
    float leave = min(hi.x, min(hi.y, hi.z));
    return leave > enter ? leave + 0.01 : 0.0;
}

#if defined(GRAFUN_VERTEX_STAGE) && defined(GRAFUN_COMPOSITE8) && defined(Sun_Bloom)
vec3 gfHeadShadow()
{
    vec4 origin = shadowModelView[3];
    origin.z += gfHeadExitDistance(vec3(0.0));
    GfShadowReceiver lens = gfPointReceiver();
#if GF_SHADOW_BIAS_TYPE == 2
    // Virtual normal in light space. The lens still tests signed occlusion.
    lens.normal = vec3(0.0, 0.0, 1.0);
#endif
    return gfReceiverShadow(shadowProjection * origin, lens, true);
}
#endif

#include "/lib/shadow_projection.glsl"
#include "/lib/shadow_presence.glsl"

// A real surface has a normal and may carry camera depth reconstruction error.
// A lens or volume sample has neither and never supplies a receiving plane.
struct GfShadowReceiver {
    vec3 normal;
    vec3 cameraError;
    bool surface;
    // Light-space error projections for the selected bias method.
    vec2 planeError;
};

GfShadowReceiver gfPointReceiver()
{
    return GfShadowReceiver(vec3(0.0), vec3(0.0), false, vec2(0.0));
}

// One normalized D24 step. This also bounds a float depth step in [0, 1).
const float gfShadowDepthUnit = 1.0 / 16777215.0;
const float gfCpdbCameraFactor = 1.5;
const ivec2 gfShadowMapSize = ivec2(shadowMapResolution);

GfShadowReceiver gfScreenReceiver(vec3 viewPos, float invProjW, vec3 worldNormal)
{
    vec3 error = vec3(0.0);
    float relativeError = 2.0 * gfShadowDepthUnit * abs(viewPos.z * invProjW);
    error = (mat3(gbufferModelViewInverse) * viewPos) * (gfCpdbCameraFactor * relativeError);
    return GfShadowReceiver(worldNormal, error, true, vec2(0.0));
}

// Surface inputs start in world space. Rotate once into the light frame.
GfShadowReceiver gfReceiverInFrame(GfShadowReceiver receiver, mat3 worldToLight)
{
#if GF_SHADOW_BIAS_TYPE != 0
    if (receiver.surface) {
        receiver.cameraError = worldToLight * receiver.cameraError;
        receiver.planeError.y = length(receiver.cameraError);
#if GF_SHADOW_BIAS_TYPE == 2
        receiver.normal = worldToLight * receiver.normal;
        receiver.planeError.x = abs(dot(receiver.normal, receiver.cameraError));
#endif
    }
#endif
    return receiver;
}

float gfAirDepthSpan = 2.0 * abs(shadowProjectionInverse[2][2]) / gfShadowDepthScale;
float gfShadowDepthRange()
{
    return gfAirDepthSpan;
}

bool gfShadowCoordInside(vec3 shadowScreenPos)
{
  return all(greaterThanEqual(shadowScreenPos, vec3(0.0))) &&
         all(lessThanEqual(shadowScreenPos, vec3(1.0)));
}

#if GF_SHADOW_BIAS_TYPE != 0
#include "/lib/cpdb.glsl"
#endif
#if GF_SHADOW_BIAS_TYPE != 1
float gfShadowDepthVisible(float receiverDepth, float blockerDepth, float bias)
{
    return step(receiverDepth - bias, blockerDepth);
}

vec3 gfDepthTapKnown(ivec2 p, float depth, bool frontLayer, float firstDepth)
{
    // No colored transparent casters: only the opaque depth is relevant.
    if (!frontLayer)
        return vec3(gfShadowDepthVisible(depth, firstDepth, 0.0));
    float front = firstDepth;
    if (gfShadowDepthVisible(depth, front, 0.0) > 0.5) return vec3(1.0);
    float solid = texelFetch(shadowtex1, p, 0).r;
    if (gfShadowDepthVisible(depth, solid, 0.0) < 0.5) return vec3(0.0);
    vec4 tint = texelFetch(shadowcolor0, p, 0);
    return tint.a > 0.75 ? vec3(1.0) : pow(tint.rgb, vec3(2.2));
}

vec3 gfDepthTap(ivec2 p, float depth, bool frontLayer)
{
    float firstDepth = frontLayer ? texelFetch(shadowtex0, p, 0).r : texelFetch(shadowtex1, p, 0).r;
    return gfDepthTapKnown(p, depth, frontLayer, firstDepth);
}
#endif

const float gfShadowInfinite = 1e30;

// XY is the depth gradient per texel, ZW corrects for radial stretching.
vec3 gfShadowTapKnown(ivec2 p, ivec2 size, vec3 clip, GfShadowReceiver receiver,
                      vec4 gradient, bool frontLayer, float firstDepth)
{
#if GF_SHADOW_BIAS_TYPE == 0
    vec2 offset = vec2(p) - clip.xy;
    // First-order expansion of the radial scale 1 / (1 - t).
    float t = dot(gradient.zw, offset);
    float dz = dot(gradient.xy, offset) * (1.0 + t);
    return gfDepthTapKnown(p, clip.z + dz, frontLayer, firstDepth);
#else
    vec2 xy;
#if GF_SHADOW_BIAS_TYPE == 2
    // Free-space point samples (including lens queries) have no sloped
    // receiver plane. Their one-texel depth tolerance is sufficient.
    if (!receiver.surface)
        return gfDepthTapKnown(p, clip.z * (0.5 * gfShadowDepthScale) + 0.5 - gfShadowDepthUnit, frontLayer, firstDepth);
#endif
    if (!frontLayer) {
        float solidOnly = firstDepth;
        if (solidOnly >= 1.0 || !gfShadowTexelXY(p, size, xy)) return vec3(1.0);
        return vec3(float(gfAirPlaneVisible(p, size, xy, solidOnly, clip,
                                           receiver, false, gfShadowInfinite)));
    }
    float front = firstDepth;
    if (front >= 1.0 || !gfShadowTexelXY(p, size, xy)) return vec3(1.0);
#if GF_SHADOW_BIAS_TYPE == 2
    // RPDB only uses the receiver plane. CPDB needs the layer type first.
    if (gfAirPlaneVisible(p, size, xy, front, clip, receiver, false, gfShadowInfinite))
        return vec3(1.0);
    float solid = texelFetch(shadowtex1, p, 0).r;
    bool transparent = front < solid;
#else
    float solid = texelFetch(shadowtex1, p, 0).r;
    bool transparent = front < solid;
    if (gfAirPlaneVisible(p, size, xy, front, clip, receiver, transparent, gfShadowInfinite))
        return vec3(1.0);
#endif
    if (!transparent) return vec3(0.0);
    if (solid < 1.0 && !gfAirPlaneVisible(p, size, xy, solid, clip, receiver, false, gfShadowInfinite))
        return vec3(0.0);
    vec4 tint = texelFetch(shadowcolor0, p, 0);
    return tint.a > 0.75 ? vec3(1.0) : pow(tint.rgb, vec3(2.2));
#endif
}

vec3 gfShadowTap(ivec2 p, ivec2 size, vec3 clip, GfShadowReceiver receiver, vec4 gradient)
{
    if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) return vec3(1.0);
    bool frontLayer = gfShadowNeedsFrontLayer();
    float firstDepth = frontLayer ? texelFetch(shadowtex0,p,0).r : texelFetch(shadowtex1,p,0).r;
    return gfShadowTapKnown(p, size, clip, receiver, gradient, frontLayer, firstDepth);
}

// Limit the opaque query to the underwater part of a refracted beam.
// The separate exit query already accounts for the air and transparent layers.
bool gfSolidSegmentVisible(vec4 clip, float verticalScale, float height)
{
    if (height <= 0.0 || verticalScale <= 0.0 || clip.w <= 0.0) return true;
    vec3 uvz = distortShadowClipPos(clip.xyz) * (0.5 / clip.w) + 0.5;
    if (!gfShadowCoordInside(uvz)) return true;
    const ivec2 size = gfShadowMapSize;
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

#if GF_SHADOW_BIAS_TYPE == 0
// Differentiate the inverse radial warp once per receiver. The radial
// direction stretches faster than the tangential direction away from center.
vec4 gfStandardGradient(vec2 xy, GfShadowReceiver receiver, ivec2 size, inout float depth)
{
    vec3 n = mat3(shadowModelView) * receiver.normal;
    float nz = max(abs(n.z), 0.05);
    vec2 slope = -n.xy * sign(n.z) / nz;
    float inverseScale = max(far, 1.0) / shadowDistance;
    xy /= inverseScale;
    float r = length(xy);
    float d = (1.0 - gfShadowWarp) + gfShadowWarp * r;
    vec2 g = slope * vec2(shadowProjectionInverse[0][0], shadowProjectionInverse[1][1]) * inverseScale;
    vec2 radial = (xy / max(r, 1e-7)) * (gfShadowWarp / (1.0 - gfShadowWarp));
    g += radial * dot(g, xy);
    vec2 gradient = g * (d * gfShadowDepthScale / shadowProjectionInverse[2][2]) / vec2(size);
    float camera = abs(dot(receiver.normal, receiver.cameraError)) / nz;
    // Bound transverse warp curvature over the center texel. Keep a
    // small allowance for interpolation across warped block triangles.
    float reach = 0.5;
    float span = 2.0 * d * reach / float(size.x);
    float curvature = span * span * (gfShadowWarp / (1.0 - gfShadowWarp))
                    * abs(shadowProjectionInverse[0][0]) * inverseScale;
    // Limit separation to 1/8 block even at low resolution or grazing angles.
    float residual = max(0.010, curvature) * length(slope);
    depth -= 1.5 * gfShadowDepthUnit + min(camera + residual, 0.125) / gfShadowDepthRange();
    return vec4(gradient, radial * (2.0 * d) / vec2(size));
}
#endif

// One shadow-map texel per visibility query. Retain the chosen depth-bias
// method and the front/opaque layers for colored transparent occluders.
vec3 gfReceiverShadow(vec4 clip, GfShadowReceiver receiver)
{
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 center = distortShadowClipPos(clip.xyz) * (0.5 / clip.w) + 0.5;
    if (!gfShadowCoordInside(center)) return vec3(1.0);
    const ivec2 size = gfShadowMapSize;
    vec3 raw = clip.xyz / clip.w;
    vec4 gradient = vec4(0.0);
#if GF_SHADOW_BIAS_TYPE == 0
    vec3 reference = vec3(center.xy * vec2(size) - 0.5, center.z);
    if (receiver.surface) gradient = gfStandardGradient(raw.xy, receiver, size, reference.z);
    else reference.z -= gfShadowDepthUnit;
#else
    vec3 reference = raw;
    receiver = gfReceiverInFrame(receiver, mat3(shadowModelView));
#endif
    ivec2 p = min(ivec2(center.xy * vec2(size)), size - 1);
    return gfShadowTap(p, size, reference, receiver, gradient);
}

vec3 gfPointShadow(vec4 clip)
{
    return gfReceiverShadow(clip, gfPointReceiver());
}

// Fog has no receiver plane. Only CPDB can use a caster plane here.
vec3 gfFogShadow(vec4 clip, bool frontLayer)
{
#if GF_SHADOW_BIAS_TYPE != 1
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 uvz = distortShadowClipPos(clip.xyz) * (0.5 / clip.w) + 0.5;
    if (!gfShadowCoordInside(uvz)) return vec3(1.0);
    const ivec2 size = gfShadowMapSize;
    ivec2 p = min(ivec2(uvz.xy * vec2(size)), size - 1);
    return gfDepthTap(p, uvz.z - gfShadowDepthUnit, frontLayer);
#else
    return gfPointShadow(clip);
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
// The halo has a free-space camera receiver. Reconstruct each actual caster
// in camera view space and reject only samples within the local head bounds.
// Using a clip-space difference cancels translation before inverse projection.
bool gfLensHeadCaster(vec2 xy, float depth, vec3 cameraClip, mat3 clipToView)
{
    precise float rawZ = fma(depth, 2.0, -1.0) / gfShadowDepthScale;
    precise vec3 viewPoint = clipToView * vec3(xy - cameraClip.xy, rawZ - cameraClip.z);
    const float modelPixel = 0.9375 / 16.0;
    const float halfWidth = 4.5 * modelPixel;
    const float centerY = 28.0 * modelPixel - 1.62;
    const vec3 headCenter = vec3(0.0, centerY, 0.0);
    // Small spatial padding for silhouette rasterization and head animation.
    // This is a view-space box, not an increased shadow-depth bias.
    const vec3 halfBounds = vec3(halfWidth + 0.05);
    return all(lessThanEqual(abs(viewPoint - headCenter), halfBounds));
}

// Single-tap lens visibility; ignore only the reconstructed local head.
vec3 gfLensCasterTap(ivec2 p, ivec2 size, vec3 cameraClip, float cameraDepth,
                     mat3 clipToView)
{
    vec2 xy;
    if (!gfShadowTexelXY(p, size, xy)) return vec3(1.0);
    if (!gfShadowNeedsFrontLayer()) {
        float solidOnly = texelFetch(shadowtex1, p, 0).r;
        if (solidOnly >= cameraDepth || gfLensHeadCaster(xy, solidOnly, cameraClip, clipToView))
            return vec3(1.0);
        return vec3(0.0);
    }
    float front = texelFetch(shadowtex0, p, 0).r;
    if (front >= cameraDepth) return vec3(1.0);
    float solid = texelFetch(shadowtex1, p, 0).r;
    bool frontHead = gfLensHeadCaster(xy, front, cameraClip, clipToView);
    bool solidBlocks = solid < cameraDepth;
    bool solidHead = solidBlocks && gfLensHeadCaster(xy, solid, cameraClip, clipToView);
    if (solidBlocks && !solidHead) return vec3(0.0);
    if (frontHead || front >= solid) return vec3(1.0);
    vec4 tint = texelFetch(shadowcolor0, p, 0);
    return tint.a > 0.75 ? vec3(1.0) : pow(tint.rgb, vec3(2.2));
}

vec3 gfHeadShadow()
{
    vec4 clip = shadowProjection * shadowModelView[3];
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 raw = clip.xyz / clip.w;
    vec3 center = distortShadowClipPos(raw) * 0.5 + 0.5;
    if (!gfShadowCoordInside(center)) return vec3(1.0);
    const ivec2 size = gfShadowMapSize;
    mat3 clipToView = mat3(gbufferModelView) * mat3(shadowModelViewInverse)
                    * mat3(shadowProjectionInverse);
    float cameraDepth = center.z - gfShadowDepthUnit;
    ivec2 p = min(ivec2(center.xy * vec2(size)), size - 1);
    return gfLensCasterTap(p, size, raw, cameraDepth, clipToView);
}
#endif

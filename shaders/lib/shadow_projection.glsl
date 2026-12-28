#ifndef GRAFUN_SHADOW_PROJECTION_GLSL
#define GRAFUN_SHADOW_PROJECTION_GLSL

// Effective depth range is controlled by this scale and Iris' projection matrix.
// XY coverage is normalized to Iris' live Minecraft render distance (`far`).
const float gfShadowDepthScale = 0.1;
const float gfShadowWarp = 0.95;
vec2 gfDistortShadowXY(vec2 xy)
{
  return xy / (gfShadowWarp * length(xy) + (1.0 - gfShadowWarp));
}

vec3 distortShadowClipPos(vec3 shadowClipPos){
  // Iris requires a compile-time shadowDistance to build its projection and
  // perform chunk culling. The larger internal anchor prevents premature
  // culling; this scale makes the actual map coverage follow live `far`.
  shadowClipPos.xy *= shadowDistance / max(far, 1.0);
  shadowClipPos.xy = gfDistortShadowXY(shadowClipPos.xy);
  // Preserve Grafun's original low-sun depth coverage.
  shadowClipPos.z *= gfShadowDepthScale;
  return shadowClipPos;
}

// All bias modes reconstruct the ray at the center of each texel.
bool gfShadowUnwarp(vec2 warped, out vec2 xy)
{
    float k = 1.0 - gfShadowWarp * length(warped);
    if (k <= 0.0) return false;
    // Undo both the radial warp and live-render-distance scaling.
    // Every consumer expects the original, unscaled clip-space ray.
    xy = warped * (((1.0 - gfShadowWarp) / k) * (max(far, 1.0) / shadowDistance));
    return true;
}

bool gfShadowTexelXY(ivec2 p, ivec2 size, out vec2 xy)
{
    if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) return false;
    vec2 warped = (vec2(p) + 0.5) * (2.0 / vec2(size)) - 1.0;
    return gfShadowUnwarp(warped, xy);
}
#endif

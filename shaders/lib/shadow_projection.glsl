#ifndef GRAFUN_SHADOW_PROJECTION_GLSL
#define GRAFUN_SHADOW_PROJECTION_GLSL

const float gfShadowDepthScale = 0.025;
const float gfShadowWarp = 0.95;
vec2 gfDistortShadowXY(vec2 xy)
{
  return xy / (gfShadowWarp * length(xy) + (1.0 - gfShadowWarp));
}

vec3 distortShadowClipPos(vec3 shadowClipPos){
  shadowClipPos.xy = gfDistortShadowXY(shadowClipPos.xy);
  // Preserve Grafun's original low-sun depth coverage.
  shadowClipPos.z *= gfShadowDepthScale;
  return shadowClipPos;
}

#if GF_SHADOW_BIAS_TYPE != 0
// Both passes must reconstruct the ray at the center of the same texel.
bool gfShadowUnwarp(vec2 warped, out vec2 xy)
{
    float k = 1.0 - gfShadowWarp * length(warped);
    if (k <= 0.0) return false;
    xy = warped * ((1.0 - gfShadowWarp) / k);
    return true;
}

bool gfShadowTexelXY(ivec2 p, ivec2 size, out vec2 xy)
{
    vec2 warped = (vec2(p) + 0.5) * (2.0 / vec2(size)) - 1.0;
    return gfShadowUnwarp(warped, xy);
}
#endif
#endif

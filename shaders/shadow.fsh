#version 450 compatibility
#include "/lib/00_globals.glsl"
#define GF_SHADOW_PRESENCE_WRITER
#include "/lib/shadow_presence.glsl"
#if GF_WATER_RENDER_TYPE == 0
#define GRAFUN_WATER_CASTER
#include "/lib/water_shadow.glsl"
#endif
#include "/lib/shadow_passthrough.glsl"
#ifdef GF_USE_NV_SHADOW_PASS
in GfCasterData { GF_CASTER_FIELDS } gfCaster;
#define gfShadowWorldXZ gfCaster.worldXZ
#define texcoord gfCaster.uv
#define glcolor gfCaster.tint
#define isWater gfCaster.water
#else
in vec2 gfShadowWorldXZ;
#endif
#ifdef GF_DUAL_WATER_SHADOW
#include "/lib/01_shadows.glsl"
#include "/lib/water_shadow_space.glsl"
#include "/lib/water_shadow_layers.glsl"
flat in int gfWaterPass;
in vec2 gfWaterPlane;
flat in vec4 gfSlopeX;
flat in vec4 gfSlopeY;
in vec3 gfHistoryCoord;
flat in vec3 gfHistoryLight;

bool gfBelowPreviousSurface(vec3 history)
{
    if (any(greaterThanEqual(abs(history.xy), vec2(1.0)))) return false;
    ivec2 pixel = ivec2(gfWaterShadowPixel(history.xy));
    if (any(greaterThanEqual(pixel, ivec2(gfWaterShadowPixels)))) return false;
    float surface = gfWaterDepthAt(pixel + gfWaterSurfaceOffset(frameCounter - 1));
    vec2 plane;
    if (!(surface < 1.0) || !gfWaterTexelPlane(pixel, plane)) return false;
    float dy = gfWaterHeightDelta(gfHistoryLight, plane - history.xy,
                                  surface - history.z);
    return dy > 0.005;
}

void gfInsertWaterDepth()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    if (any(greaterThanEqual(pixel, ivec2(gfWaterShadowPixels)))) return;
    vec2 plane;
    if (!gfWaterTexelPlane(pixel, plane) || any(greaterThanEqual(abs(plane), vec2(1.0)))) return;
    // Correct raster interpolation from the warped triangle to this ray.
    vec2 dp = plane - gfWaterPlane;
    vec4 correction = dp.x * gfSlopeX + dp.y * gfSlopeY;
    if (gfWaterPass == 1 && !gfBelowPreviousSurface(gfHistoryCoord + correction.yzw)) return;
    float depth = gl_FragCoord.z + correction.x;
    if (!(depth >= 0.0 && depth < 1.0)) return;
    ivec2 dst = gfWaterPass == 2 ? pixel + gfWaterSurfaceOffset(frameCounter) : gfWaterBlockerPixel(pixel);
    imageAtomicMin(gfWaterLayers, dst, floatBitsToUint(depth));
}

#endif
uniform sampler2D gtexture;
uniform int renderStage;
#ifndef GF_USE_NV_SHADOW_PASS
in vec2 texcoord;
in vec4 glcolor;
flat in float isWater;
#endif
#include "/lib/shadow_caster_depth.glsl"
flat in vec3 gfFacePointClip;
flat in vec3 gfShadowFaceNormal;
flat in vec3 gfShadowWaterBaseNormal;
#if GF_SHADOW_BIAS_TYPE == 1
/* RENDERTARGETS: 0,1 */
layout(location = 1) out vec4 gfNormalColor;
/*
const int shadowcolor1Format = RGBA16F;
*/
const vec4 shadowcolor1ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
#else
/* RENDERTARGETS: 0 */
#endif
layout(location = 0) out vec4 color;

void main() {
  // Ignore terrain AO in both shadow projections. Preserve entity/translucent opacity.
  bool terrain = renderStage == MC_RENDER_STAGE_TERRAIN_SOLID ||
                 renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT ||
                 renderStage == MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED;
  float casterAlpha = terrain ? 1.0 : glcolor.a;
#ifdef GF_DUAL_WATER_SHADOW
  if (gfWaterPass != 0) {
    if (gfWaterPass == 1 && texture(gtexture, texcoord).a * casterAlpha < 0.1) discard;
    gfInsertWaterDepth();
    discard;
  }
#endif

  bool water = isWater > 0.5 && renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT;
  // Reject cutouts before inverse warping and reconstructing plane depth.
#if GF_WATER_RENDER_TYPE == 0
  if (!water) {
#endif
    color = texture(gtexture, texcoord) * vec4(glcolor.rgb, casterAlpha);
    if (isWater < -0.5) {
        // Ice casts no blue tint; preserve the transparent depth layer.
        color = vec4(1.0);
    } else if (water ? color.a <= 0.0 : color.a < 0.1) discard;
#if GF_WATER_RENDER_TYPE == 0
  }
#endif
  gl_FragDepth = gfShadowCasterDepth(gfFacePointClip, gfShadowFaceNormal);
#if GF_SHADOW_BIAS_TYPE == 1
  // Cutouts that survive discard belong to the opaque depth pass.
  bool transparent = renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT || isWater > 0.5;
  gfNormalColor = transparent ? vec4(0.0) : vec4(gfShadowFaceNormal, 1.0);
#endif
  if (water) {
#if GF_WATER_RENDER_TYPE == 0
    gfMarkShadowCaster(GF_SHADOW_WATER_BIT);
    color = gfEncodeWaterShadow(gfShadowWorldXZ, gfShadowWaterBaseNormal);
    return;
#else
    gfMarkShadowCaster(GF_SHADOW_WATER_BIT);
    color = vec4(mix(vec3(1.0), color.rgb, color.a), 0.5);
    return;
#endif
  }

  if (isWater <= 0.5 && renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT)
    gfMarkShadowCaster(GF_SHADOW_TRANSPARENT_BIT);
  color.a = 0.5; // Values above 0.75 are reserved for water.
}

#version 430
#include "/lib/setting.glsl"
layout(local_size_x=16, local_size_y=16) in;
// Reuse the atlas before composite5 replaces opaque bounds with front bounds.
#if !defined(GF_FAR_SCREEN_SHADOWS) && defined(GF_HIZ_SSR) && defined(GF_WATER_REFRACTION) && GF_REFRACTION_TYPE == 0
#define GF_REFRACTION_DEMAND
#define GF_TRACE_OPAQUE
#include "/lib/hiz_build.glsl"
#else
// Keep the paired fragment pass and its synchronization without launching lanes.
const ivec3 workGroups = ivec3(0, 1, 1);
void main() {}
#endif

#version 430
#include "/lib/setting.glsl"
layout(local_size_x=16, local_size_y=16) in;
// Reuse the atlas before composite5 replaces opaque bounds with front bounds.
#if defined(GF_HIZ_SSR) && defined(GF_WATER_REFRACTION) && !defined(GF_ANALYTIC_REFRACTION)
#define GF_TRACE_OPAQUE
#include "/lib/hiz_build.glsl"
#else
const ivec3 workGroups = ivec3(1,1,1);
void main() {}
#endif

#version 430
#include "/lib/setting.glsl"
#if !defined(GF_FAR_SCREEN_SHADOWS) && defined(GF_HIZ_SSR) && defined(GF_WATER_REFRACTION) && GF_REFRACTION_TYPE == 0
#define GF_REFRACTION_DEMAND
#define GF_TRACE_OPAQUE
#include "/lib/hiz_upper.glsl"
#else
layout(local_size_x=1,local_size_y=1) in;
const ivec3 workGroups=ivec3(0,1,1);
void main(){}
#endif
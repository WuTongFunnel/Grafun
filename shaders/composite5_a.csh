#version 430
#include "/lib/setting.glsl"
#if defined(GF_HIZ_SSR) && defined(GRAFUN_REFLECTIONS)
#include "/lib/hiz_upper.glsl"
#else
layout(local_size_x=1,local_size_y=1) in;
const ivec3 workGroups=ivec3(0,1,1);
void main(){}
#endif
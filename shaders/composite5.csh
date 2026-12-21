#version 430
#include "/lib/setting.glsl"
layout(local_size_x=16, local_size_y=16) in;
#if defined(GF_HIZ_SSR) && defined(GRAFUN_REFLECTIONS)
#include "/lib/hiz_build.glsl"
#else
const ivec3 workGroups = ivec3(1,1,1);
void main() {}
#endif

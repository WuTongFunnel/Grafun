#version 430
#include "/lib/setting.glsl"
#ifdef GF_FAR_SCREEN_SHADOWS
#define GF_TRACE_OPAQUE
#define gfDepthTiles gfShadowTiles
#include "/lib/hiz_upper.glsl"
#else
layout(local_size_x=1,local_size_y=1) in;
const ivec3 workGroups=ivec3(0,1,1);
void main(){}
#endif
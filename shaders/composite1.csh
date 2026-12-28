#version 430
#include "/lib/setting.glsl"
#ifdef GF_FAR_SCREEN_SHADOWS
layout(local_size_x=16, local_size_y=16) in;
#define GF_TRACE_OPAQUE
#define gfDepthTiles gfShadowTiles
#include "/lib/hiz_build.glsl"
#else
layout(local_size_x=1, local_size_y=1) in;
// Keep the paired fragment pass and its synchronization without launching lanes.
const ivec3 workGroups = ivec3(0, 1, 1);
void main() {}
#endif

#version 450 compatibility
/* RENDERTARGETS: 2 */
#define GF_BLOOM_DIVISOR 8
#define GF_BLOOM_SOURCE colortex3
#define GF_BLOOM_DETAIL colortex2
#include "/lib/21_bloom_pass.glsl"

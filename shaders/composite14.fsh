#version 450 compatibility
/* RENDERTARGETS: 9 */
#define GF_BLOOM_DIVISOR 32
#define GF_BLOOM_SOURCE colortex3
#include "/lib/21_bloom_pass.glsl"

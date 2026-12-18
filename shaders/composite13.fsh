#version 450 compatibility
/* RENDERTARGETS: 3 */
#define GF_BLOOM_DIVISOR 16
#define GF_BLOOM_SOURCE colortex2
#include "/lib/21_bloom_pass.glsl"

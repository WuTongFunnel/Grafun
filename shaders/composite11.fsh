#version 450 compatibility
/* RENDERTARGETS: 5 */
#define GF_BLOOM_DIVISOR 4
#define GF_BLOOM_SOURCE colortex4
#include "/lib/21_bloom_pass.glsl"

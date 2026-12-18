#version 450 compatibility
/* RENDERTARGETS: 15 */
#define GF_BLOOM_DIVISOR 64
#define GF_BLOOM_SOURCE colortex9
#include "/lib/21_bloom_pass.glsl"

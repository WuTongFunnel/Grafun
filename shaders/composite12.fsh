#version 450 compatibility
/* RENDERTARGETS: 2 */
#define GF_BLOOM_DIVISOR 8
#define GF_BLOOM_SOURCE colortex5
#include "/lib/21_bloom_pass.glsl"

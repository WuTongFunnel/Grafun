#version 450 compatibility
/* RENDERTARGETS: 4 */
#define GF_BLOOM_DIVISOR 2
#define GF_BLOOM_SOURCE colortex0
#include "/lib/21_bloom_pass.glsl"

#include "/lib/setting.glsl"
#include "/lib/20_bloom.glsl"

uniform sampler2D GF_BLOOM_SOURCE;
#ifdef GF_BLOOM_DETAIL
uniform sampler2D GF_BLOOM_DETAIL;
#endif
layout(location = 0) out vec4 result;

void main() {
    vec2 size = vec2(textureSize(GF_BLOOM_SOURCE, 0));
    vec2 uv = gl_FragCoord.xy * float(GF_BLOOM_DIVISOR) / size;
#ifdef GF_BLOOM_DETAIL
    vec3 detail = texelFetch(GF_BLOOM_DETAIL, ivec2(gl_FragCoord.xy), 0).rgb;
    vec3 coarse = gfBloomTent9(GF_BLOOM_SOURCE, uv, GF_BLOOM_DIVISOR * 2);
    // Keep a constant field constant regardless of scatter and level count.
    vec3 filtered = mix(detail, coarse, Bloom_Scatter);
#else
    vec3 filtered = gfBloomDown13(GF_BLOOM_SOURCE, uv, GF_BLOOM_DIVISOR / 2);
#endif
    result = vec4(filtered, 1.0);
}

#version 450 compatibility
/* RENDERTARGETS: 5 */
#include "/lib/setting.glsl"
#include "/lib/bloom_weights.glsl"
uniform sampler2D gfBloomEighthSampler;
uniform sampler2D colortex5;
layout(location=0) out vec4 result;

void main()
{
    ivec2 p = ivec2(gl_FragCoord.xy);
    ivec2 first = gfBloomFirst(p);
    ivec2 limit = max(textureSize(colortex5,0)/8,ivec2(1))-1;
    vec4 wx = gfBloomWeights(p.x), wy = gfBloomWeights(p.y);
    vec3 coarse = vec3(0.0);
    for (int y=0;y<4;++y)
    for (int x=0;x<4;++x) {
        ivec2 q = clamp(first+ivec2(x,y),ivec2(0),limit);
        coarse += wx[x]*wy[y]*texelFetch(gfBloomEighthSampler,q,0).rgb;
    }
    result = vec4(mix(texelFetch(colortex5,p,0).rgb,coarse,Bloom_Scatter),1.0);
}

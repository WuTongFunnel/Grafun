#version 430
#include "/lib/setting.glsl"
#include "/lib/20_bloom.glsl"
#include "/lib/bloom_weights.glsl"

// One group reconstructs 64x64 pixels at 1/8 resolution. Expand the input
// rectangles by the full filter support so no group reads another's writes.
layout(local_size_x=16,local_size_y=16) in;
const vec2 workGroupsRender = vec2(0.03125,0.03125);
uniform sampler2D colortex3;
uniform sampler2D colortex2;
layout(rgba16f) uniform writeonly image2D gfBloomEighth;

// Packed FP16 preserves the rounding between the original RGBA16F passes.
// Layout: 32x32 down32, 14x14 down64, 22x22 up32, 36x36 up16.
shared uvec2 tile[3000];
const int down32 = 0, down64 = 1024, up32 = 1220, up16 = 1704;

uvec2 gfPackBloom(vec3 c)
{
    return uvec2(packHalf2x16(c.xy), packHalf2x16(vec2(c.z,0.0)));
}
vec3 gfLoadBloom(int index)
{
    uvec2 h = tile[index];
    return vec3(unpackHalf2x16(h.x),unpackHalf2x16(h.y).x);
}

// Down13 samples halfway between texels on both axes. Average each
// 2x2 footprint explicitly, including edge replication on odd viewports.
vec3 gfBox32(ivec2 p, ivec2 limit, ivec2 base)
{
    ivec2 a = clamp(p-1,ivec2(0),limit) - base;
    ivec2 b = clamp(p,ivec2(0),limit) - base;
    return 0.25 * (gfLoadBloom(a.x+32*a.y) + gfLoadBloom(b.x+32*a.y)
                 + gfLoadBloom(a.x+32*b.y) + gfLoadBloom(b.x+32*b.y));
}
vec3 gfDown64(ivec2 q, ivec2 limit, ivec2 base)
{
    ivec2 p = 2*q+1;
    vec3 c = 4.0*gfBox32(p,limit,base);
    for (int i=-1;i<=1;i+=2) {
        c += 2.0*gfBox32(p+ivec2(i*2,0),limit,base);
        c += 2.0*gfBox32(p+ivec2(0,i*2),limit,base);
        for (int j=-1;j<=1;j+=2) {
            ivec2 d = ivec2(i,j);
            c += 4.0*gfBox32(p+d,limit,base);
            c += gfBox32(p+2*d,limit,base);
        }
    }
    return c / 32.0;
}
vec3 gfReconstruct(ivec2 p, ivec2 base, ivec2 limit, int offset, int stride)
{
    ivec2 first = gfBloomFirst(p);
    vec4 wx = gfBloomWeights(p.x), wy = gfBloomWeights(p.y);
    vec3 c = vec3(0);
    for (int y=0;y<4;++y)
    for (int x=0;x<4;++x) {
        ivec2 q = clamp(first + ivec2(x,y),ivec2(0),limit) - base;
        c += wx[x]*wy[y]*gfLoadBloom(offset + q.y*stride + q.x);
    }
    return c;
}
void main()
{
    ivec2 size = textureSize(colortex3,0);
    ivec2 outBase = ivec2(gl_WorkGroupID.xy)*64;
    ivec2 end8 = max(size/8,ivec2(1))-1;
    if (any(greaterThan(outBase,end8))) return;
    ivec2 end16 = max(size/16,ivec2(1))-1;
    ivec2 end32 = max(size/32,ivec2(1))-1;
    ivec2 end64 = max(size/64,ivec2(1))-1;
    ivec2 a = outBase/4-8, b = outBase/8-3;
    ivec2 c = outBase/4-3, d = outBase/2-2;
    int lane = int(gl_LocalInvocationIndex);
    for (int i=lane;i<1024;i+=256) {
        ivec2 p = clamp(a+ivec2(i%32,i/32),ivec2(0),end32);
        vec2 uv = (vec2(p)+0.5)*32.0/vec2(size);
        tile[down32+i] = gfPackBloom(gfBloomDown13(colortex3,uv,16));
    }
    barrier();
    if (lane<196) {
        ivec2 p = clamp(b+ivec2(lane%14,lane/14),ivec2(0),end64);
        tile[down64+lane] = gfPackBloom(gfDown64(p,end32,a));
    }
    barrier();
    for (int i=lane;i<484;i+=256) {
        ivec2 p = clamp(c+ivec2(i%22,i/22),ivec2(0),end32);
        ivec2 q = p-a;
        vec3 detail = gfLoadBloom(down32+q.x+32*q.y);
        tile[up32+i] = gfPackBloom(mix(detail,gfReconstruct(p,b,end64,down64,14),Bloom_Scatter));
    }
    barrier();
    for (int i=lane;i<1296;i+=256) {
        ivec2 p = clamp(d+ivec2(i%36,i/36),ivec2(0),end16);
        vec3 detail = texelFetch(colortex3,p,0).rgb;
        tile[up16+i] = gfPackBloom(mix(detail,gfReconstruct(p,c,end32,up32,22),Bloom_Scatter));
    }
    barrier();
    for (int i=lane;i<4096;i+=256) {
        ivec2 p = outBase+ivec2(i%64,i/64);
        if (any(greaterThan(p,end8))) continue;
        vec3 detail = texelFetch(colortex2,p,0).rgb;
        vec3 result = mix(detail,gfReconstruct(p,d,end16,up16,36),Bloom_Scatter);
        imageStore(gfBloomEighth,p,vec4(result,1));
    }
}

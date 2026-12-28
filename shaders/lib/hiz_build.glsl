const vec2 workGroupsRender = vec2(0.5, 0.5);
#include "/lib/hiz_layout.glsl"
#ifdef GF_REFRACTION_DEMAND
uniform usampler2D gfRefractionDemandSampler;
#endif
layout(rg32f) uniform writeonly image2D gfDepthTiles;
#if !defined(GF_TRACE_OPAQUE) && defined(GRAFUN_REFLECTIONS)
uniform usampler2D gfReflectionDemandSampler;
#endif
#ifdef GF_TRACE_OPAQUE
uniform sampler2D depthtex1;
#define GF_depthtex0 depthtex1
#else
uniform sampler2D depthtex0;
#define GF_depthtex0 depthtex0
#endif
uniform mat4 gbufferProjectionInverse;
#ifdef DISTANT_HORIZONS
#ifdef GF_TRACE_OPAQUE
uniform sampler2D dhDepthTex1;
#define GF_dhDepthTex0 dhDepthTex1
#else
uniform sampler2D dhDepthTex0;
#define GF_dhDepthTex0 dhDepthTex0
#endif
uniform mat4 dhProjectionInverse;
#endif
shared vec2 ranges[256];

void addDepth(inout vec2 bounds, float d, mat4 invP)
{
    if (d >= 1.0) return;
    float ndcZ = d * 2.0 - 1.0;
    float w = invP[2][3] * ndcZ + invP[3][3];
    if (abs(w) < 1e-20) { bounds = vec2(0.0, 1e30); return; }
    float z = -(invP[2][2] * ndcZ + invP[3][2]) / w;
    bounds = vec2(min(bounds.x,z), max(bounds.y,z));
}

void main()
{
#ifdef GF_REFRACTION_DEMAND
    if (texelFetch(gfRefractionDemandSampler, ivec2(0), 0).r == 0u) return;
#endif
#if !defined(GF_TRACE_OPAQUE) && defined(GRAFUN_REFLECTIONS)
    // The flag is immutable throughout this dispatch. Every invocation in
    // a workgroup takes the same branch, before any shared-memory barriers.
    if (texelFetch(gfReflectionDemandSampler, ivec2(0), 0).r == 0u) return;
#endif
    ivec2 size = textureSize(GF_depthtex0, 0);
    if(!gfHiZUsable(size,imageSize(gfDepthTiles)))return;
    ivec2 base = ivec2(gl_GlobalInvocationID.xy) * 2;
    vec2 bounds = vec2(1e30, -1e30);
    if (all(lessThanEqual(base+2, size))) {
        // Gather at the common corner. The zwyx swizzle restores row-major order.
        vec2 uv = vec2(base + 1) / vec2(size);
        vec4 nativeDepth = textureGather(GF_depthtex0, uv).zwyx;
#ifdef DISTANT_HORIZONS
        ivec2 dhSize = textureSize(GF_dhDepthTex0, 0);
        vec4 dhDepth = textureGather(GF_dhDepthTex0, vec2(base + 1) / vec2(dhSize)).zwyx;
#endif
        for (int i = 0; i < 4; ++i) {
            addDepth(bounds, nativeDepth[i], gbufferProjectionInverse);
#ifdef DISTANT_HORIZONS
            addDepth(bounds, dhDepth[i], dhProjectionInverse);
#endif
        }
    } else {
        for(int y=0;y<2;++y)for(int x=0;x<2;++x){
            ivec2 p=base+ivec2(x,y);
            if(any(greaterThanEqual(p,size)))continue;
            addDepth(bounds,texelFetch(GF_depthtex0,p,0).r,gbufferProjectionInverse);
#ifdef DISTANT_HORIZONS
            if(all(lessThan(p,textureSize(GF_dhDepthTex0,0))))
                addDepth(bounds,texelFetch(GF_dhDepthTex0,p,0).r,dhProjectionInverse);
#endif
        }
    }
    if(all(lessThan(base,size)))
        imageStore(gfDepthTiles,base>>1,vec4(bounds,0,0));
    int id = int(gl_LocalInvocationIndex);
    ivec2 local = ivec2(gl_LocalInvocationID.xy);
    ranges[id] = bounds;
    for (int level=2; level<=5; ++level) {
        barrier();
        int stride = 1 << (level-1);
        if (any(notEqual(local & (stride - 1), ivec2(0)))) continue;
        {
            int k = stride/2;
            vec2 b = ranges[id+k], c = ranges[id+16*k], d = ranges[id+17*k];
            bounds.x = min(min(bounds.x,b.x),min(c.x,d.x));
            bounds.y = max(max(bounds.y,b.y),max(c.y,d.y));
            if (level < 5) ranges[id] = bounds;
        }
        if (all(lessThan(base,size)))
            imageStore(gfDepthTiles,gfTileAddress(size,base>>level,level),vec4(bounds,0,0));
    }
}

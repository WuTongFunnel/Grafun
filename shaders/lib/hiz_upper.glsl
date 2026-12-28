#include "/lib/hiz_layout.glsl"
layout(local_size_x=16,local_size_y=16) in;
const ivec3 workGroups=ivec3(1,1,1);
layout(rg32f) coherent uniform image2D gfDepthTiles;
#ifdef GF_REFRACTION_DEMAND
uniform usampler2D gfRefractionDemandSampler;
#endif
#if !defined(GF_TRACE_OPAQUE) && defined(GRAFUN_REFLECTIONS)
uniform usampler2D gfReflectionDemandSampler;
#endif
#ifdef GF_TRACE_OPAQUE
uniform sampler2D depthtex1;
#define GF_UPPER_DEPTH depthtex1
#else
uniform sampler2D depthtex0;
#define GF_UPPER_DEPTH depthtex0
#endif
void main()
{
#ifdef GF_REFRACTION_DEMAND
    if(texelFetch(gfRefractionDemandSampler,ivec2(0),0).r==0u)return;
#endif
#if !defined(GF_TRACE_OPAQUE) && defined(GRAFUN_REFLECTIONS)
    if(texelFetch(gfReflectionDemandSampler,ivec2(0),0).r==0u)return;
#endif
    ivec2 size=textureSize(GF_UPPER_DEPTH,0);
    if(!gfHiZUsable(size,imageSize(gfDepthTiles)))return;
    uint id=gl_LocalInvocationIndex;
    int top=gfHiZTopLevel(size);
    for(int level=6;level<=top;++level){
        ivec2 count=gfHiZTileCount(size,level),childCount=gfHiZTileCount(size,level-1);
        ivec2 ratio=gfHiZTileSize(size,level)/gfHiZTileSize(size,level-1);
        for(uint idx=id;idx<uint(count.x*count.y);idx+=256u){
            ivec2 tile=ivec2(int(idx)%count.x,int(idx)/count.x);
            vec2 range=vec2(1e30,-1e30);
            for(int y=0;y<ratio.y;++y)for(int x=0;x<ratio.x;++x){
                ivec2 child=tile*ratio+ivec2(x,y);
                if(any(greaterThanEqual(child,childCount)))continue;
                vec2 r=imageLoad(gfDepthTiles,gfTileAddress(size,child,level-1)).rg;
                range=vec2(min(range.x,r.x),max(range.y,r.y));
            }
            imageStore(gfDepthTiles,gfTileAddress(size,tile,level),vec4(range,0,0));
        }
        memoryBarrierImage();
        barrier();
    }
}
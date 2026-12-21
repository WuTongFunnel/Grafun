const vec2 workGroupsRender = vec2(0.5, 0.5);
#include "/lib/hiz_layout.glsl"
layout(rg32f) uniform writeonly image2D gfDepthTiles;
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

void addDepth(inout vec2 bounds, vec2 xy, float d, mat4 invP)
{
    if (d >= 0.999999) return;
    vec4 h = invP * vec4(xy, d * 2.0 - 1.0, 1.0);
    if (abs(h.w) < 1e-20) { bounds = vec2(0.0, 1e30); return; }
    float z = -h.z / h.w;
    bounds = vec2(min(bounds.x,z), max(bounds.y,z));
}

void main()
{
    ivec2 size = textureSize(GF_depthtex0, 0);
    ivec2 base = ivec2(gl_GlobalInvocationID.xy) * 2;
    vec2 bounds = vec2(1e30, -1e30);
    if (all(lessThanEqual(base+2, size))) {
        for (int y=0; y<2; ++y)
        for (int x=0; x<2; ++x) {
            ivec2 px = base + ivec2(x,y);
            vec2 uv = (vec2(px)+0.5)/vec2(size);
            addDepth(bounds, uv*2.0-1.0, texelFetch(GF_depthtex0,px,0).r, gbufferProjectionInverse);
#ifdef DISTANT_HORIZONS
            // Bound both candidates; the exact DDA resolves visibility at L0.
            addDepth(bounds, uv*2.0-1.0, textureLod(GF_dhDepthTex0,uv,0.0).r, dhProjectionInverse);
#endif
        }
    }
    int id = int(gl_LocalInvocationIndex);
    ivec2 local = ivec2(gl_LocalInvocationID.xy);
    ranges[id] = bounds;
    for (int level=1; level<=5; ++level) {
        barrier();
        int stride = 1 << (level-1);
        if (any(notEqual(local % stride, ivec2(0)))) continue;
        if (level > 1) {
            int k = stride/2;
            vec2 b = ranges[id+k], c = ranges[id+16*k], d = ranges[id+17*k];
            bounds.x = min(min(bounds.x,b.x),min(c.x,d.x));
            bounds.y = max(max(bounds.y,b.y),max(c.y,d.y));
            ranges[id] = bounds;
        }
        if (all(lessThanEqual(base+(1<<level),size)))
            imageStore(gfDepthTiles,gfTileAddress(size,base>>level,level),vec4(bounds,0,0));
    }
}

#ifndef GF_SCREEN_SHADOW_GLSL
#define GF_SCREEN_SHADOW_GLSL

#ifndef GF_FAR_SCREEN_SHADOWS
// Match the horizontal native/DH boundary, independent of camera pitch.
bool gfBeyondShadowRange(vec2 cameraXZ)
{
    return dot(cameraXZ, cameraXZ) >= far * far;
}
#endif

#if defined(GF_FAR_SCREEN_SHADOWS) && !defined(GF_PRE_OPAQUE_HIZ)
#include "/lib/hiz_layout.glsl"
uniform sampler2D gfShadowTilesSampler;

float gfScreenShadowBlend(float distanceBlocks)
{
    float radius = min(far, gfCasterRadius);
    return smoothstep(radius * (5.0 / 6.0), radius, distanceBlocks);
}

float gfShadowSceneDepth(ivec2 p)
{
    float depth = texelFetch(depthtex1, p, 0).r;
    mat4 invProj = gbufferProjectionInverse;
#ifdef DISTANT_HORIZONS
    if (depth >= 1.0) {
        depth = texelFetch(dhDepthTex1, p, 0).r;
        invProj = dhProjectionInverse;
    }
#endif
    if (depth >= 1.0) return 1e30;
    float z = depth * 2.0 - 1.0;
    return -(invProj[2][2] * z + invProj[3][2]) /
            (invProj[2][3] * z + invProj[3][3]);
}

// Traverse complete 2..32 pixel tiles. Depth is positive view distance.
// Skip disjoint intervals, descend overlapping cells and confirm at level zero.
// Clip the light ray against the visible camera frustum in homogeneous
// coordinates. Each inward plane is linear in world-ray distance.
float gfScreenFarZ(mat4 invP)
{
    float w = invP[2][3] + invP[3][3];
    return abs(w) > 1e-12 ? -(invP[2][2]+invP[3][2])/w : max(far, 1.0);
}
float gfFullScreenShadowReach(vec3 origin, vec3 dir)
{
    vec4 a = gbufferProjection * vec4(origin, 1.0);
    vec4 v = gbufferProjection * vec4(dir, 0.0);
    a.xy += a.w * djlitter;
    v.xy += v.w * djlitter;
    float farZ = max(far, gfScreenFarZ(gbufferProjectionInverse));
#ifdef DISTANT_HORIZONS
    farZ = max(farZ, gfScreenFarZ(dhProjectionInverse));
#endif
    farZ = max(farZ, 1.0) + 4.0;
    // The maximum possible segment in the finite camera frustum is bounded.
    float reach = 2.0 * (farZ + length(origin)) *
        max(1.0, max(1.0/abs(gbufferProjection[0][0]),1.0/abs(gbufferProjection[1][1])));
    vec4 q = vec4(a.w+a.x, a.w-a.x, a.w+a.y, a.w-a.y);
    vec4 dq = vec4(v.w+v.x, v.w-v.x, v.w+v.y, v.w-v.y);
    if (any(lessThan(q,vec4(0.0)))) return 0.0;
    for (int i=0;i<4;++i) {
        if (dq[i]<-1e-10) reach=min(reach,q[i]/-dq[i]);
    }
    if (dir.z>1e-10) reach=min(reach,(-origin.z-0.01)/dir.z);
    else if (dir.z<-1e-10) reach=min(reach,max(farZ+origin.z,0.0)/-dir.z);
    return max(reach,0.0);
}

float gfScreenVisibility(vec3 origin, ivec2 skipPixel)
{
    if (origin.z >= -0.01) return 1.0;
    vec3 dir = normalize(shadowLightPosition);
    float footprint = max(0.02, -2.0 * origin.z / (viewHeight * abs(gbufferProjection[1][1])));
    float reach = gfFullScreenShadowReach(origin, dir);
    if (!(reach > 1e-5)) return 1.0;
    if (dir.z > 0.0) reach = min(reach, (-origin.z - 0.01) / dir.z);
    vec3 endPos = origin + dir * reach;
    vec4 a = gbufferProjection * vec4(origin, 1.0);
    vec4 b = gbufferProjection * vec4(endPos, 1.0);
    if (min(a.w,b.w) <= 0.0) return 1.0;
    ivec2 size = textureSize(depthtex1, 0);
    vec2 screen = vec2(size);
    vec2 start = (0.5 + 0.5 * (a.xy / a.w + djlitter)) * screen;
    vec2 delta = 0.5 * screen * (b.xy / b.w - a.xy / a.w);
    if (any(lessThan(start, vec2(0.0))) || any(greaterThanEqual(start, screen))) return 1.0;
    vec2 invStep = 1.0 / max(abs(delta), vec2(1e-8));
    vec2 forward = step(vec2(0.0), delta);
    vec2 k = 1.0 / vec2(a.w, b.w);
    vec2 zOverW = -vec2(origin.z, endPos.z) * k;
    float bias = max(0.08, footprint * 0.8);
    float thickness = max(1.5, 3.0 * footprint);
    float t = 0.0;
    float z0 = -origin.z;
    int topLevel=gfHiZUsable(size,textureSize(gfShadowTilesSampler,0)) ? gfHiZTopLevel(size) : 0;
    int level = topLevel;
    while (t < 1.0) {
        vec2 cursor = start + delta * t;
        ivec2 p = ivec2(floor(cursor + sign(delta) * 0.00025));
        if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) break;
        ivec2 width=level==0?ivec2(1):gfHiZTileSize(size,level);
        ivec2 tile=p/width;
        ivec2 lo=tile*width,hi=min(lo+width,size);
        vec2 edge=mix(vec2(lo),vec2(hi),forward);
        vec2 exits = abs(edge - start) * invStep;
        if (abs(delta.x) < 1e-8) exits.x = 1.0;
        if (abs(delta.y) < 1e-8) exits.y = 1.0;
        float nextT = min(1.0, min(exits.x, exits.y));
        float z1 = mix(zOverW.x,zOverW.y,nextT) / mix(k.x,k.y,nextT);
        float nearZ = min(z0,z1), farZ = max(z0,z1);
        if (level > 0) {
            vec2 bounds = texelFetch(gfShadowTilesSampler, gfTileAddress(size,tile,level), 0).rg;
            float pad = max(0.001, farZ * 1e-5);
            if (farZ + pad >= bounds.x + bias && nearZ - pad <= bounds.y + thickness) {
                --level;
                continue;
            }
        } else if (any(notEqual(p, skipPixel))) {
            float sceneZ = gfShadowSceneDepth(p);
            if (farZ >= sceneZ + bias && nearZ <= sceneZ + thickness) {
                vec2 border = min(cursor, screen - cursor);
                float fade = smoothstep(0.0, 8.0, min(border.x,border.y));
                // Do not attenuate an actual distant hit merely because it
                // is near the end of the full-screen ray.
                return 1.0 - fade;
            }
        }
        if (nextT >= 1.0 || nextT <= t) break;
        t = nextT;
        z0 = z1;
        level = min(level + 1, topLevel);
    }
    return 1.0;
}

#endif

// Volume scattering is always shadow-map based; screen shadow traversal is
// only for solid surface receivers.
vec3 gfVolumeVisibility(vec3 pos, vec4 clip, bool frontLayer)
{
    return gfFogShadow(clip,frontLayer);
}
vec3 gfVolumeVisibility(vec3 pos, vec4 clip)
{
    return gfVolumeVisibility(pos,clip,gfShadowNeedsFrontLayer());
}
#endif
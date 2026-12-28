#ifdef GF_HIZ_SSR
#include "/lib/hiz_layout.glsl"
#ifdef GF_REFRACTION_DEMAND
uniform usampler2D gfRefractionDemandSampler;
#endif
layout(rg32f) uniform readonly image2D gfDepthTiles;
#if !defined(GF_TRACE_OPAQUE) && defined(GRAFUN_REFLECTIONS)
uniform usampler2D gfReflectionDemandSampler;
#endif
#endif
// Coordinate conventions:
//   worldPos: camera-relative WORLD coordinates
//   rayVS: camera/view coordinates (forward = negative Z)
//   P0/P1: screen PIXELS; DDA visits each crossed pixel cell
//   k=1/clip.w, Q=viewPos*k -> perspective-correct interpolation
// =============================================================
// Returns pixel center UV, distance along the normalized ray, validity.
vec4 gfTraceScene(vec3 originWS, vec3 direction, float maxDistance, float thickness)
{
    const float BIG = 1e30;
    vec2 resolution = vec2(viewWidth, viewHeight);
    vec3 startVS = (gbufferModelView * vec4(originWS, 1.0)).xyz;
    vec3 dirVS = mat3(gbufferModelView) * direction;
    vec3 endVS = startVS + dirVS * maxDistance;

    // Clip ONLY against the native near plane. DH extends the FAR plane.
    float nearZ = (gbufferProjectionInverse[3][2] - gbufferProjectionInverse[2][2])
                / (gbufferProjectionInverse[3][3] - gbufferProjectionInverse[2][3]);
    float safeNearZ = nearZ - 0.01;
    if (startVS.z >= safeNearZ)
        return vec4(0.0);

    if (endVS.z >= safeNearZ)
    {
        float denom = endVS.z - startVS.z;
        if (abs(denom) < 1e-7)
            return vec4(0.0);
        float tClip = clamp((safeNearZ - startVS.z) / denom, 0.0, 1.0);
        endVS = mix(startVS, endVS, tClip);
    }

    vec4 clip0 = gbufferProjection * vec4(startVS, 1.0);
    vec4 clip1 = gbufferProjection * vec4(endVS, 1.0);
    if (clip0.w <= 0.0 || clip1.w <= 0.0)
        return vec4(0.0);

    vec2 P0 = (clip0.xy / clip0.w * 0.5 + 0.5) * resolution;
    vec2 P1 = (clip1.xy / clip1.w * 0.5 + 0.5) * resolution;
#ifdef TAA
    P0 += 0.5 * djlitter * resolution;
    P1 += 0.5 * djlitter * resolution;
#endif
    vec2 D = P1 - P0;
#ifndef GF_TRACE_OPAQUE
    if (dot(D, D) < 0.25) return vec4(0.0);
#endif
    // Starting point must be inside the viewport.
    if (any(lessThan(P0, vec2(0.0))) ||
        any(greaterThanEqual(P0, resolution)))
        return vec4(0.0);

    // Perspective-correct ray view position at screen-space fraction t:
    //   viewPos(t) = mix(Q0, Q1, t) / mix(k0, k1, t)
    float k0 = 1.0 / clip0.w;
    float k1 = 1.0 / clip1.w;
    vec3 Q0 = startVS * k0;
    vec3 Q1 = endVS * k1;

    // Amanatides-Woo DDA in 2D pixel grid, not world-space marching.
    ivec2 cell = ivec2(floor(P0));
    ivec2 stepCell = ivec2(sign(D));

    float tDeltaX = BIG;
    float tDeltaY = BIG;
    float tMaxX   = BIG;
    float tMaxY   = BIG;

    if (abs(D.x) > 1e-7)
    {
        tDeltaX = abs(1.0 / D.x);
        float nextX = floor(P0.x) + (D.x > 0.0 ? 1.0 : 0.0);
        tMaxX = max((nextX - P0.x) / D.x, 0.0);
    }
    if (abs(D.y) > 1e-7)
    {
        tDeltaY = abs(1.0 / D.y);
        float nextY = floor(P0.y) + (D.y > 0.0 ? 1.0 : 0.0);
        tMaxY = max((nextY - P0.y) / D.y, 0.0);
    }

#ifdef GF_HIZ_SSR
    vec2 delta = vec2(tDeltaX, tDeltaY);
    bvec2 increasing = greaterThan(stepCell, ivec2(0));
    ivec2 screenSize=ivec2(resolution);
    int topLevel=gfHiZTopLevel(screenSize),level=topLevel;
    bool tilesReady=gfHiZUsable(screenSize,imageSize(gfDepthTiles));
#if !defined(GF_TRACE_OPAQUE) && defined(GRAFUN_REFLECTIONS)
    // A skipped atlas contains previous-frame depths. Fall back to exact
    // pixel DDA if a caller ever asks for a ray despite a zero flag.
    tilesReady = tilesReady && texelFetch(gfReflectionDemandSampler, ivec2(0), 0).r != 0u;
#endif
#endif
#if defined(GF_REFRACTION_DEMAND) && defined(GF_HIZ_SSR)
    tilesReady = tilesReady && texelFetch(gfRefractionDemandSampler, ivec2(0), 0).r != 0u;
#endif
    float tEnter = 0.0;

    for (int i = 0; ; ++i)
    {
#ifdef GF_TRACE_OPAQUE
        // A refracted ray can stay inside its starting pixel.
        if (i != 0) {
#endif
        // Advance to NEXT pixel cell. This skips the origin cell.
        float tBoundary = min(tMaxX, tMaxY);
        if (tBoundary >= 1.0 || tBoundary >= BIG * 0.5)
            break;

        bool stepX = tMaxX <= tMaxY + 1e-7;
        bool stepY = tMaxY <= tMaxX + 1e-7;
        if (stepX)
        {
            cell.x += stepCell.x;
            tMaxX += tDeltaX;
        }
        if (stepY)
        {
            cell.y += stepCell.y;
            tMaxY += tDeltaY;
        }

        tEnter = max(0.0, tBoundary);
#ifdef GF_TRACE_OPAQUE
        }
#endif
        float tExit = min(1.0, min(tMaxX, tMaxY));
        if (tExit <= tEnter)
            continue;

        if (cell.x < 0 || cell.y < 0 ||
            cell.x >= int(viewWidth) || cell.y >= int(viewHeight))
            break;

#ifdef GF_HIZ_SSR
        // Preserve the original two self-hit exclusions. Jump only over
        // disjoint depth intervals, leaving the next crossing to the DDA.
        if (tilesReady && i >= 2) {
            vec2 boundary = vec2(tMaxX, tMaxY);
            float a = -mix(Q0.z,Q1.z,tEnter) / max(mix(k0,k1,tEnter),1e-20);
            bool skipped = false;
            for (; level > 0; --level) {
                ivec2 width=gfHiZTileSize(screenSize,level),tile=cell/width,lo=tile*width;
                ivec2 last=mix(lo,min(lo+width,screenSize)-1,increasing);
                ivec2 remaining = abs(last - cell);
                vec2 exits = boundary + vec2(remaining) * delta;
                float endT = min(1.0, min(exits.x, exits.y));
                vec2 bounds = imageLoad(gfDepthTiles, gfTileAddress(screenSize,tile,level)).rg;
                if (!(bounds.x > 0.0) || isnan(bounds.y)) break;
                float b = -mix(Q0.z,Q1.z,endT) / max(mix(k0,k1,endT),1e-20);
                float pad = 1e-5 * max(1.0,max(a,b));
                if (max(a,b)+pad >= bounds.x && min(a,b)-pad <= bounds.y+thickness)
                    continue;
                if (endT >= 1.0) return vec4(0.0);
                ivec2 advance = ivec2(clamp(ceil((endT-boundary-1e-7)/delta),
                                             vec2(0.0), vec2(remaining)));
                cell += advance * stepCell;
                tMaxX += float(advance.x)*tDeltaX;
                tMaxY += float(advance.y)*tDeltaY;
                level = min(level+1,topLevel);
                skipped = true;
                break;
            }
            if (skipped) continue;
            level = 1;
        }
#endif
        vec2 sampleUV = (vec2(cell) + 0.5) / resolution;
        // Empty pixels cannot contribute a geometry hit. Reject before the
        // inverse perspective interpolation and the projection matrix multiply.
        float sceneDepth = 1.0;
#ifdef DISTANT_HORIZONS
        bool sampleIsDistant;
        #ifdef GF_TRACE_OPAQUE
        // Native opaque geometry owns the rear G-buffer when present.
        // Otherwise use the actual DH opaque depth, not the native sky value.
        float candidateDepth = texelFetch(depthtex1, cell, 0).r;
        sampleIsDistant = false;
        if (candidateDepth >= 1.0) {
            candidateDepth = texelFetch(dhDepthTex1, cell, 0).r;
            sampleIsDistant = candidateDepth < 1.0;
        }
        if (!sampleIsDistant)
            sceneDepth = candidateDepth;
        #else
        float candidateDepth = gfDhFrontDepthAt(cell, sampleIsDistant);
        if (!sampleIsDistant)
            sceneDepth = candidateDepth;
        #endif
        float dhDepth = candidateDepth;
        if (sampleIsDistant) {
            if (dhDepth >= 1.0)
                continue;
        } else if (sceneDepth >= 1.0) {
            continue;
        }
#else
        // Match the depth layer used by the corresponding Hi-Z build.
        #ifdef GF_TRACE_OPAQUE
        sceneDepth = texelFetch(depthtex1, cell, 0).r;
        #else
        sceneDepth = texelFetch(depthtex0, cell, 0).r;
        #endif
        if (sceneDepth >= 1.0)
            continue;
#endif

        float tMid = 0.5 * (tEnter + tExit);

        // Native clip-space Z/W is affine along the already-projected
        // screen segment: ndcZ(t)=mix(clip0.z/clip0.w,clip1.z/clip1.w,t).
        // Both endpoint clip.w values were checked positive at the top,
        // so recomputing a perspective-correct rayVS and then multiplying
        // by gbufferProjection is unnecessary for native candidates.
#ifdef DISTANT_HORIZONS
        if (sampleIsDistant)
        {
            // DH uses a different projection; keep its original test.
            float kMid = mix(k0, k1, tMid);
            vec3 rayVS = mix(Q0, Q1, tMid) / max(kMid, 1e-20);
            vec4 dhClip = dhProjection * vec4(rayVS, 1.0);
            if (dhClip.w <= 0.0 || abs(dhClip.z) > dhClip.w)
                continue;
        }
        else
#endif
        {
            float nativeNdcZ = mix(clip0.z * k0, clip1.z * k1, tMid);
            if (abs(nativeNdcZ) > 1.0)
                continue;
        }

        float sceneViewZ;
#ifdef DISTANT_HORIZONS
        if (sampleIsDistant)
        {
            sceneViewZ = gfDhViewZ(sampleUV, dhDepth);
        }
        else
#endif
        {
            float ndcZ = sceneDepth * 2.0 - 1.0;
            float sceneW = gbufferProjectionInverse[2][3] * ndcZ
                         + gbufferProjectionInverse[3][3];
            if (abs(sceneW) < 1e-20)
                continue;
            sceneViewZ = (gbufferProjectionInverse[2][2] * ndcZ
                        + gbufferProjectionInverse[3][2]) / sceneW;
        }

        // Evaluate the range of ray depths traversed INSIDE THIS pixel.
        // This prevents missing thin geometry when the ray moves a long
        // distance in view space in only one screen-space pixel.
        float zEnter = mix(Q0.z, Q1.z, tEnter) /
            max(mix(k0, k1, tEnter), 1e-20);
        float zExit = mix(Q0.z, Q1.z, tExit) /
            max(mix(k0, k1, tExit), 1e-20);
        float rayNearZ = max(zEnter, zExit);
        float rayFarZ  = min(zEnter, zExit);

        // View-space Z is negative in front of the camera.
        // The scene surface must intersect or be just in front of the ray.
        if (rayFarZ <= sceneViewZ &&
            rayNearZ >= sceneViewZ - thickness)
        {
#ifdef GF_TRACE_OPAQUE
            float entry = length(mix(Q0,Q1,tEnter) / max(mix(k0,k1,tEnter),1e-20) - startVS);
            float leave = length(mix(Q0,Q1,tExit) / max(mix(k0,k1,tExit),1e-20) - startVS);
            float travel = abs(dirVS.z) > 1e-6
                ? clamp((sceneViewZ-startVS.z)/dirVS.z, entry, leave) : entry;
            if (travel <= 0.005) continue;
            return vec4(sampleUV, travel, 1.0);
#else
            if (i < 2) continue;
            return vec4(sampleUV, 0.0, 1.0);
#endif
        }
    }

    return vec4(0.0);
}

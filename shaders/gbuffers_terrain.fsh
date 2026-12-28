
#version 450 compatibility
#include "/lib/19_prejitter3d.glsl"
const bool colortex1Clear = false;
uniform sampler2D lightmap;
uniform sampler2D gtexture;
// No colortex0 MIP level is used; avoid misleading pack directives.
// colortex14 is accessed by texelFetch at LOD 0: no mipmap required.
uniform float alphaTestRef = 0.1;
/*
const int colortex10Format = RGB16F;
*/
/*
const int colortex12Format = RGBA16F;
*/
in vec2 lmcoord;
in vec2 texcoord;
flat in vec4 gfTerrainUvRect;
flat in float gfPlantSunTag;
in vec4 glcolor;

in vec3 normal;

#ifdef TAA
/* RENDERTARGETS: 0,9,1,2,3,6 */
#else
/* RENDERTARGETS: 0,9,1,2,3 */
#endif
layout(location = 0) out vec4 color;
layout(location = 2) out vec4 lightmapData;
layout(location = 3) out vec4 encodedNormal;
layout(location = 4) out vec4 watercolor;
#ifdef TAA
layout(location = 5) out vec4 prevJitter3D;
#endif

#define TERRAIN_AF 1 // [1 2 4 8 16]

vec4 sampleTerrainAF(vec2 uv) {
#if TERRAIN_AF == 1
    return texture(gtexture, uv);
#else
    // J maps screen pixels to atlas texels. Diagonalize J * transpose(J)
    // to find the footprint axes even when the UV derivatives are skewed.
    vec2 size = vec2(textureSize(gtexture, 0));
    vec2 dx = dFdx(uv) * size;
    vec2 dy = dFdy(uv) * size;
    vec2 diag = dx * dx + dy * dy;
    float off = dx.x * dx.y + dy.x * dy.y;
    float gap = length(vec2(diag.x - diag.y, 2.0 * off));
    float major = sqrt(0.5 * (diag.x + diag.y + gap));
    vec2 mid = gfTerrainUvRect.xy;
    vec2 halfSize = gfTerrainUvRect.zw;
    // Missing midpoint or non-rectangular UVs: avoid extrapolating across sprites.
    if (any(lessThanEqual(mid, vec2(0.0))) ||
        any(greaterThan(abs(uv - mid), halfSize + 0.5 / size)))
        return textureGrad(gtexture, uv, dx / size, dy / size);

    // The singular values multiply to |det J|. Avoid cancellation at grazing angles.
    float minor = abs(dx.x * dy.y - dx.y * dy.x) / max(major, 1e-8);
    float width = max(max(minor, 1.0), major / float(TERRAIN_AF));
    // Reserve half a texel at the coarsest contributing mip for bilinear filtering.
    // Limit LOD before the mip footprint exceeds the face.
    vec2 faceSize = round(2.0 * halfSize * size);
    float faceLod = floor(log2(max(1.0, min(faceSize.x, faceSize.y))));
    // textureLod clamps at the sampler's highest available mip. The face and
    // footprint bounds are already sufficient; no per-fragment level query.
    float lod = min(log2(width), faceLod);
    vec2 safeRadius = max(halfSize - 0.5 * exp2(ceil(lod)) / size, vec2(0.0));
    vec2 lo = mid - safeRadius;
    vec2 hi = mid + safeRadius;
    int taps = clamp(int(ceil(major / width - 1e-5)), 1, TERRAIN_AF);
    if (taps == 1) return textureLod(gtexture, clamp(uv, lo, hi), lod);

    // Choose the better-conditioned eigenvector for the major axis.
    vec2 axis = diag.x >= diag.y
        ? vec2(gap + diag.x - diag.y, 2.0 * off)
        : vec2(2.0 * off, gap + diag.y - diag.x);
    vec2 span = normalize(axis) * major / size;
    vec4 sum = vec4(0.0);
    for (int i = 0; i < taps; ++i) {
        float t = (float(i) + 0.5) / float(taps) - 0.5;
        sum += textureLod(gtexture, clamp(uv + t * span, lo, hi), lod);
    }
    return sum / float(taps);
#endif
}

void gfSceneColorMain() {
#ifdef TAA
    vec3 preJitterPosition = gfSamplePreJitter3D();
#endif
    // separateAo stores occlusion in vertex alpha. Only atlas alpha controls coverage.
    color = sampleTerrainAF(texcoord);
    if (color.a < alphaTestRef) discard;
    color.rgb *= glcolor.rgb;

    watercolor = vec4(1, 1, 1, 0);
    lightmapData = vec4(lmcoord, 0.0, 1.0);
    // Normal alpha tags 2.0 for grass, 3.0 for leaves; 1.0 for other terrain.
    encodedNormal = vec4(normal * 0.5 + 0.5, gfPlantSunTag);
#ifdef TAA
    prevJitter3D = vec4(preJitterPosition, 1.0);
#endif
}

// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    gfSceneAlphaOut = vec4(glcolor.a, 0.0, 0.0, 1.0);
}

#include "/lib/voxel_grid.glsl"
layout(r32ui) uniform uimage3D gfVoxelFaces;
uniform sampler2D gtexture;
uniform int renderStage;
in vec3 gfVoxelFlat[];
in float gfVoxelBlockLight[];

// Capture before clipping to the shadow frustum. Only rasterized Minecraft
// terrain meshes are available; ignore entities, fluids and non-cubic quads.
void gfCaptureVoxelFace()
{
    if (renderStage != MC_RENDER_STAGE_TERRAIN_SOLID &&
        renderStage != MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED &&
        renderStage != MC_RENDER_STAGE_TERRAIN_CUTOUT) return;
    vec3 a = gfVoxelFlat[0] + gfGridOffset();
    if (any(lessThan(a, vec3(-0.1))) || any(greaterThan(a, vec3(gfGridSize) + 0.1))) return;

    vec3 b = gfVoxelFlat[1] + gfGridOffset();
    vec3 c = gfVoxelFlat[2] + gfGridOffset();
    vec3 lo = min(a, min(b, c)), hi = max(a, max(b, c));
    vec3 roundedLo = round(lo), roundedHi = round(hi);
    if (any(greaterThan(max(abs(lo-roundedLo), abs(hi-roundedHi)), vec3(0.012)))) return;
    vec3 n = cross(b-a, c-a);
    vec3 an = abs(n);
    int axis = an.x > an.y ? (an.x > an.z ? 0 : 2) : (an.y > an.z ? 1 : 2);
    vec3 expected = vec3(1.0);
    expected[axis] = 0.0;
    if (any(notEqual(roundedHi-roundedLo, expected)) || an[axis] < 0.97) return;
    ivec3 cell = ivec3(roundedLo);
    if (n[axis] > 0.0) cell[axis] -= 1;
    if (!gfGridContains(cell)) return;

    vec2 uv0 = min(GF_CAPTURE_UV(0), min(GF_CAPTURE_UV(1), GF_CAPTURE_UV(2)));
    vec2 uv1 = max(GF_CAPTURE_UV(0), max(GF_CAPTURE_UV(1), GF_CAPTURE_UV(2)));
    vec2 pixels = (uv1 - uv0) * vec2(textureSize(gtexture, 0));
    float lod = floor(log2(max(1.0, min(pixels.x, pixels.y) + 0.25)));
    vec4 texel = textureLod(gtexture, (uv0 + uv1) * 0.5, lod);
    if (texel.a < 0.25) return;
    vec3 tint = (GF_CAPTURE_TINT(0).rgb + GF_CAPTURE_TINT(1).rgb + GF_CAPTURE_TINT(2).rgb) / 3.0;
    float lm = (gfVoxelBlockLight[0] + gfVoxelBlockLight[1] + gfVoxelBlockLight[2]) / 3.0;
    uint blockLevel = uint(round(clamp(lm, 0.0, 1.0) * 15.0));
    // RGB888 + 4-bit block light. Reserve zero for a missing face.
    uint data = packUnorm4x8(vec4(texel.rgb * tint, 0.0)) | (blockLevel << 24u);
    // Both triangles can address one face. Deterministic, no competing stores.
    imageAtomicMax(gfVoxelFaces, gfFaceAddress(cell, axis, n[axis]), max(1u, data));
}

#ifndef GRAFUN_VOXEL_GRID
#define GRAFUN_VOXEL_GRID

// One block per voxel. Z slabs store +X,-X,+Y,-Y,+Z,-Z in that order.
// Address relative to the block containing the camera, even at negative X/Z.
const ivec3 gfGridSize = ivec3(96, 64, 96);

vec3 gfGridOffset()
{
    return vec3(gfGridSize / 2) + fract(cameraPosition);
}

bool gfGridContains(ivec3 cell)
{
    return all(greaterThanEqual(cell, ivec3(0))) && all(lessThan(cell, gfGridSize));
}

ivec3 gfFaceAddress(ivec3 cell, int axis, float normalSign)
{
    int face = 2 * axis + (normalSign < 0.0 ? 1 : 0);
    return cell + ivec3(0, 0, face * gfGridSize.z);
}
#endif

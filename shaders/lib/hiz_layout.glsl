// Pack complete 2x2 tiles on the left, stack 4..32 on the right.
ivec2 gfTileAddress(ivec2 size, ivec2 tile, int level)
{
    if (level == 1) return tile;
    return tile + ivec2(size.x / 2, size.y / 2 - (size.y >> (level - 1)));
}

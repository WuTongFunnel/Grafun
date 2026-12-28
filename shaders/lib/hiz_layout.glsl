#ifndef GF_HIZ_LAYOUT_GLSL
#define GF_HIZ_LAYOUT_GLSL
// Each axis stops at two tiles, giving a 2x2 top on rectangular screens.
ivec2 gfHiZAxisCaps(ivec2 size) { return max(ivec2(1),findMSB(max(size-1,ivec2(1)))); }
int gfHiZTopLevel(ivec2 size) { ivec2 c=gfHiZAxisCaps(size);return max(c.x,c.y); }
ivec2 gfHiZTileSize(ivec2 size,int level) {return ivec2(1)<<min(ivec2(level),gfHiZAxisCaps(size));}
ivec2 gfHiZTileCount(ivec2 size,int level) {ivec2 b=gfHiZTileSize(size,level);return (size+b-1)/b;}
// Ceil-sized tiles retain odd viewport edges; padding rows prevent overlap.
ivec2 gfTileAddress(ivec2 size,ivec2 tile,int level)
{
    if(level==1)return tile;
    int e=min(level,gfHiZAxisCaps(size).y);
    int stride=1<<(e-1);
    int y=(size.y+1)/2-(size.y+stride-1)/stride+(e-2)+2*(level-e);
    return tile+ivec2((size.x+1)/2,y);
}
bool gfHiZUsable(ivec2 size,ivec2 atlas)
{
    if(any(lessThan(size,ivec2(64))))return false;
    int top=gfHiZTopLevel(size);
    ivec2 end=gfTileAddress(size,ivec2(0),top)+gfHiZTileCount(size,top);
    return all(greaterThanEqual(atlas,ivec2((size.x+1)/2+(size.x+3)/4,max((size.y+1)/2,end.y))));
}
#endif
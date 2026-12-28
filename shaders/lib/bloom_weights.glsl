// Exact separable weights of Tent9 at the two 2x reconstruction phases.
// Bilinear interpolation expands the three taps to four source texels.
vec4 gfBloomWeights(int x)
{
    return ((x & 1) == 0 ? vec4(1,5,7,3) : vec4(3,7,5,1)) * (1.0 / 16.0);
}
ivec2 gfBloomFirst(ivec2 p)
{
    return (p >> 1) - 2 + (p & 1);
}

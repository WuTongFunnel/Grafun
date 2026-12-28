layout(rgba16f) uniform writeonly image2D gfPhotonNoiseTex;
// frameCounter is shared by composite7 metering and photon noise.

uint gfPhotonNoiseHash(uint value) {
    value ^= value >> 16u;
    value *= 0x7feb352du;
    value ^= value >> 15u;
    value *= 0x846ca68bu;
    return value ^ (value >> 16u);
}

uint gfPhotonNoiseBaseSeed(ivec2 pixel) {
    return uint(pixel.x) * 0x9e3779b9u
         ^ uint(pixel.y) * 0x85ebca6bu
         ^ uint(frameCounter) * 0xc2b2ae35u;
}

float gfPhotonNoiseUniform(uint channelSeed, uint sampleIndex) {
    uint seed = channelSeed ^ sampleIndex * 0x165667b1u;
    return float(gfPhotonNoiseHash(seed) >> 8u) * (1.0 / 16777216.0);
}

void gfWriteNoise(ivec2 noisePixel) {

    vec3 noise;
    uint baseSeed = gfPhotonNoiseBaseSeed(noisePixel);
    for (int channel = 0; channel < 3; ++channel) {
        uint channelSeed = baseSeed ^ uint(channel) * 0x27d4eb2fu;
        float samples = gfPhotonNoiseUniform(channelSeed, 0u)
                      + gfPhotonNoiseUniform(channelSeed, 1u)
                      + gfPhotonNoiseUniform(channelSeed, 2u);
        noise[channel] = 2.0 * samples - 3.0;
    }
    imageStore(gfPhotonNoiseTex, noisePixel, vec4(noise, 1.0));
}
void gfGenerateNoise()
{
    ivec2 p = ivec2(gl_GlobalInvocationID.xy);
    ivec2 stride = ivec2(gl_NumWorkGroups.xy * gl_WorkGroupSize.xy);
    ivec2 extent = imageSize(gfPhotonNoiseTex);
    for (int y = p.y; y < extent.y; y += stride.y)
    for (int x = p.x; x < extent.x; x += stride.x)
        gfWriteNoise(ivec2(x, y));
}

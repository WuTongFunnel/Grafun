#version 430
#include "/lib/00_globals.glsl"
const ivec3 workGroups = ivec3(1, 1, 1);

#if defined(GF_SKY_FACES) || defined(GF_SKY_CARD)
layout(local_size_x = GF_SKY_SPHERE_SAMPLES, local_size_y = 1, local_size_z = 1) in;
#define GF_SKY_COMPUTE
#include "/lib/function.glsl"
#include "/lib/ambient_earth.glsl"
layout(rgba32f) writeonly uniform image2D cimage2;

// The LUT contains scattering only. Add the attenuated ground or stars
// exactly once. Reverse the ray to evaluate the finite ground segment.
vec3 gfSkyIncident(vec3 dir)
{

    vec3 origin = vec3(0.0);
    float distanceToGround = gfEarthSurfaceDistance(origin, dir);
    vec3 T;
    vec3 background;
    if (distanceToGround >= 0.0) {
        vec3 n = normalize(dir * distanceToGround - earth_core_position);
        background = gfAmbientEarth(n);
        // Stay above the sphere so rounding cannot select its far-side exit.
        vec3 surface = earth_core_position + n * (MC_r + max(1e-4, MC_r * 2e-7));
        vec3 cameraT = onlyafterT(origin, -dir);
        T = distanceToGround == 0.0 ? vec3(1.0)
            : clamp(onlyafterT(surface, -dir) / max(cameraT, vec3(1e-20)), 0.0, 1.0);
    } else {
        T = onlyafterT(origin, dir);
        background = gfStarRadiance(dir);
    }
    return gfSampleSkyViewScattering(dir) + T * background;
}

const uint lanes = gl_WorkGroupSize.x;
// Equal solid-angle bands. Mirror across the equator and rotate each
// sample by quarter turns so the four horizontal faces have equal weight.
vec3 gfIrradianceDirection(uint i)
{
#if GF_SKY_SPHERE_SAMPLES >= 8 && (GF_SKY_SPHERE_SAMPLES & (GF_SKY_SPHERE_SAMPLES - 1)) == 0
    const uint bands = lanes / 8u;
    uint band = i % bands;
    float y = (float(band) + 0.5) / float(bands);
    float azimuth = (float(bitfieldReverse(band)) * 2.3283064365386963e-10
                   + 0.5 / float(bands)) * (PI / 2.0);
    vec2 xz = sqrt(1.0 - y * y) * vec2(cos(azimuth), sin(azimuth));
    if ((i & bands) != 0u) xz = vec2(-xz.y, xz.x);
    if ((i & (2u * bands)) != 0u) xz = -xz;
    return vec3(xz.x, i < lanes / 2u ? y : -y, xz.y);
#elif GF_SKY_SPHERE_SAMPLES == 2
    return normalize(vec3(i == 0u ? 1.0 : -1.0));
#else
    // Fibonacci sphere for arbitrary counts, including odd workgroup sizes.
    float y = 1.0 - (2.0 * float(i) + 1.0) / float(lanes);
    float azimuth = PI * 0.25 + float(i) * 2.39996323;
    float radius = sqrt(max(0.0, 1.0 - y * y));
    return vec3(radius * cos(azimuth), y, radius * sin(azimuth));
#endif
}
#ifdef GF_SKY_FACES
shared vec3 faces[6][lanes];
#endif
#ifdef GF_SKY_CARD
shared vec3 card[lanes];
#endif

void main()
{
    calculateVertexCommon();
    uint i = gl_LocalInvocationIndex;
    vec3 dir = gfIrradianceDirection(i);
    vec3 L = gfSkyIncident(dir);
#ifdef GF_SKY_FACES
    for (int axis = 0; axis < 3; ++axis) {
        float cosine = dir.yxz[axis];
        faces[2 * axis][i] = L * max(cosine, 0.0);
        faces[2 * axis + 1][i] = L * max(-cosine, 0.0);
    }
#endif
#ifdef GF_SKY_CARD
    vec3 normal = normalize(gbufferModelViewInverse[2].xyz);
    card[i] = L * max(dot(dir, normal), 0.0);
#endif
    barrier();
    for (uint remaining = lanes; remaining > 1u; remaining = (remaining + 1u) / 2u) {
        // Keep the unpaired middle lane for the next round.
        uint stride = (remaining + 1u) / 2u;
        if (i < remaining / 2u) {
#ifdef GF_SKY_FACES
            for (int face = 0; face < 6; ++face)
                faces[face][i] += faces[face][i + stride];
#endif
#ifdef GF_SKY_CARD
            card[i] += card[i + stride];
#endif
        }
        barrier();
    }
    const float solidAngle = 4.0 * PI / float(lanes);
#ifdef GF_SKY_FACES
    for (uint f = i; f < 6u; f += lanes)
        imageStore(cimage2, ivec2(1 + int(f), 0), vec4(faces[f][0] * solidAngle, 1.0));
#endif
#ifdef GF_SKY_CARD
    if (i == 0u)
        imageStore(cimage2, ivec2(7, 0), vec4(card[0] * solidAngle, 1.0));
#endif
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
void main() {}
#endif

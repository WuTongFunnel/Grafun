#version 430
#include "/lib/setting.glsl"
#ifdef GF_GROUND_FOG_LUT
#define GF_SKY_COMPUTE
#define GF_FULL_SKY_RAYS
#define GF_GROUND_FOG_COMPUTE_STAGE
#define GF_PRE_OPAQUE_HIZ
#include "/lib/function.glsl"
#include "/lib/16_ground_fog.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(25, 13, 1);
layout(rgba32f) uniform writeonly image2D gfGroundFogSkyView;

void main()
{
    // Deferred1 marks exactly the frame on which its direction LUT changed.
    // This pass follows composite.fsh, which writes the current environment mean.
    if (texelFetch(colortex13, ivec2(GF_SKY_FOG_REFRESH_FRAME_X, 0), 0).a != float(frameCounter))
        return;
    ivec2 xy = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(xy, GF_SKYVIEW_SIZE))) return;
    calculateVertexCommon();
    vec3 dir = normalize(gfSkyViewUVToDirection(gfSkyViewTexelToUnit(xy)));
    vec3 T, S;
    gfSkyLocalFogFactors(vec3(0.0), dir, vec3(0.0), false, false, T, S);
    imageStore(gfGroundFogSkyView, xy, vec4(S, clamp(T.r, 0.0, 1.0)));
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(0, 1, 1);
void main() {}
#endif
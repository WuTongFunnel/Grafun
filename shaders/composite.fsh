#version 450 compatibility
#include "/lib/function.glsl"
#include "/lib/17_parallel_skylight.glsl"

/*
const int colortex14Format = RGBA16F;
*/
/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 skylight;
uniform sampler2D cSampler2;

void main()
{
    ivec2 uv = ivec2(gl_FragCoord.xy);
    skylight = texelFetch(colortex14, uv, 0);

#ifdef GF_SKY_FACES
    // Preserve the existing cache layout: +/-Y, +/-X, +/-Z.
    if (uv.x < 3 && uv.y < 2) {
        int face = 2 * uv.x + uv.y;
        skylight.rgb = texelFetch(cSampler2, ivec2(1 + face, 0), 0).rgb;
        return;
    }
#endif
#if GF_GROUND_FOG_ENABLED != 0 || defined(GF_VOXEL_RT)
    if (uv.x == 3 && uv.y == 0)
    {
        vec3 sumRadiance = vec3(0.0);
        for (int i = 0; i < GF_GENERIC_SAMPLE_COUNT; ++i)
            sumRadiance += texelFetch(colortex14,
                ivec2(GF_GENERIC_SAMPLE_X + i, GF_GENERIC_SAMPLE_Y), 0).rgb;
        skylight = vec4(sumRadiance / float(GF_GENERIC_SAMPLE_COUNT), 1.0);
        return;
    }
#endif

#if !defined(Realtime_Sunlight) || defined(GF_VOXEL_RT)
    if (uv.x == 3 && uv.y == 1)
    {
        skylight.rgb = light_color * onlyafterT(vec3(0.0), sun_world);
        return;
    }
    if (uv.x == 3 && uv.y == 2)
    {
        skylight.rgb = moon_color * onlyafterT(vec3(0.0), -sun_world);
        return;
    }
#endif
}

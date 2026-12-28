#version 450 compatibility
#include "/lib/function.glsl"


/*
const int colortex14Format = RGBA16F;
*/
/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 skylight;
uniform sampler2D cSampler2;
#if GF_WATER_RENDER_TYPE == 0 && defined(GF_DEEP_FOG_CACHE)
#include "/lib/deep_fog_cache.glsl"
#endif

void main()
{
    ivec2 uv = ivec2(gl_FragCoord.xy);
    skylight = texelFetch(colortex14, uv, 0);
#if GF_WATER_RENDER_TYPE == 0 && defined(GF_DEEP_FOG_CACHE)
    if (uv.y == 1 && uv.x >= 8 && uv.x <= 10) {
        gfUpdateDeepFog(uv, skylight);
        return;
    }
#endif
#ifdef GF_SKY_FACES
    // Preserve the existing cache layout: +/-Y, +/-X, +/-Z.
    if (uv.x < 3 && uv.y < 2) {
        int face = 2 * uv.x + uv.y;
        skylight.rgb = texelFetch(cSampler2, ivec2(1 + face, 0), 0).rgb;
        return;
    }
#endif
    if (all(equal(uv, GF_GENERIC_SKY_CACHE_POS)))
    {
        // Generic environment mean comes from the current-frame Sky-View LUT.
        skylight = texelFetch(cSampler2, ivec2(0, 0), 0);
        return;
    }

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

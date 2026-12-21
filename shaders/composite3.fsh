#version 450 compatibility
#include "/lib/function.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_fog.glsl"
#endif

/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 cacheValue;

// Round keys to the storage precision before testing the previous frame.
vec4 gfFogKey(vec4 v)
{
    return vec4(unpackHalf2x16(packHalf2x16(v.xy)), unpackHalf2x16(packHalf2x16(v.zw)));
}

void main()
{
    ivec2 px = ivec2(gl_FragCoord.xy);
    cacheValue = texelFetch(colortex14, px, 0);
#ifdef GF_DEEP_FOG_CACHE
    if (px.y != 1 || px.x < 8 || px.x > 10) return;
    // For a vertical ray only solar elevation matters. RGB also tracks
    // atmospheric changes and the sky illumination used by gfMarchWaterView.
#ifdef Realtime_Sunlight
    vec3 sun = light_color * onlyafterT(vec3(0.0), sun_world);
#else
    vec3 sun = texelFetch(colortex14, ivec2(3,1), 0).rgb;
#endif
#if GF_GROUND_FOG_ENABLED != 0 || defined(GF_VOXEL_RT)
    vec3 sky = texelFetch(colortex14, ivec2(3,0), 0).rgb;
#elif !defined(Realtime_Skylight)
    vec3 sky = texelFetch(colortex14, ivec2(0,0), 0).rgb;
#else
    vec3 sky = vec3(0.0);
#endif
    vec4 sunKey = gfFogKey(vec4(sun, sun_world.y));
    // Separate the two optical presets even at identical density.
    vec4 skyKey = gfFogKey(vec4(sky, GF_WATER_DENSITY + gfWaterSigmaA.r * 32.0));
    if (px.x == 9) { cacheValue = sunKey; return; }
    if (px.x == 10) { cacheValue = skyKey; return; }
    if (cacheValue.a == gfFogKey(vec4(-GF_WATER_IOR)).x &&
        all(equal(sunKey, texelFetch(colortex14, ivec2(9,1), 0))) &&
        all(equal(skyKey, texelFetch(colortex14, ivec2(10,1), 0)))) return;
    vec3 fog = gfMarchWaterView(vec3(0.0), vec3(0.0), vec3(0.0,-11000.0,0.0),
                               true, false, true, true);
    cacheValue = vec4(fog, -GF_WATER_IOR);
#endif
}

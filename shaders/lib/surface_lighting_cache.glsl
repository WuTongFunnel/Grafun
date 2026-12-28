// Only the lighting fullscreen draw uses these frame-constant cache entries.
#ifdef GRAFUN_VERTEX_STAGE
#define GF_LIGHT_IO flat out
#else
#define GF_LIGHT_IO flat in
#endif
#ifndef Realtime_Sunlight
GF_LIGHT_IO vec3 gfCachedSolar;
GF_LIGHT_IO vec3 gfCachedLunar;
#endif
#ifndef GF_VOXEL_RT
GF_LIGHT_IO mat3 gfSkyPositive;
GF_LIGHT_IO mat3 gfSkyNegative;
#endif
GF_LIGHT_IO vec3 gfCachedGlobalSkyMean;
#undef GF_LIGHT_IO

#ifdef GRAFUN_VERTEX_STAGE
void gfLoadSurfaceLights()
{
    gfSurfacePresence = gfShadowPresenceBits();
    // Equal-solid-angle mean radiance, excluding the direct solar disc.
    gfCachedGlobalSkyMean = texelFetch(colortex14, GF_GENERIC_SKY_CACHE_POS, 0).rgb;
#ifndef Realtime_Sunlight
    gfCachedSolar = texelFetch(colortex14, ivec2(3,1), 0).rgb;
    gfCachedLunar = texelFetch(colortex14, ivec2(3,2), 0).rgb;
#endif
#ifndef GF_VOXEL_RT
    // Cache rows select sign. Columns are stored in Y, X, Z order.
    gfSkyPositive = mat3(texelFetch(colortex14, ivec2(1,0), 0).rgb,
                         texelFetch(colortex14, ivec2(0,0), 0).rgb,
                         texelFetch(colortex14, ivec2(2,0), 0).rgb);
    gfSkyNegative = mat3(texelFetch(colortex14, ivec2(1,1), 0).rgb,
                         texelFetch(colortex14, ivec2(0,1), 0).rgb,
                         texelFetch(colortex14, ivec2(2,1), 0).rgb);
#endif
}
#elif !defined(GF_VOXEL_RT)
vec3 gfCachedSky(vec3 n)
{
    vec3 w = n*n;
    return w.x * (n.x > 0.0 ? gfSkyPositive[0] : gfSkyNegative[0])
         + w.y * (n.y > 0.0 ? gfSkyPositive[1] : gfSkyNegative[1])
         + w.z * (n.z > 0.0 ? gfSkyPositive[2] : gfSkyNegative[2]);
}
#endif

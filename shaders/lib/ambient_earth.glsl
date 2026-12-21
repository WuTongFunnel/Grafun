#ifndef GRAFUN_AMBIENT_EARTH_GLSL
#define GRAFUN_AMBIENT_EARTH_GLSL

// Approximate SCIAMACHY reflectances at 680, 551 and 443 nm (RGB proxies).
// Open circles in Fig. 9, https://doi.org/10.5194/egusphere-2026-1631
// Original 2003-2010 spectra: https://doi.org/10.1002/2014RG000449
const vec3 gfEarthMeanAlbedo = vec3(0.255, 0.263, 0.315);

// n is the outward unit normal at the Earth intersection.
// Return radiance at the surface; the caller handles the camera path.
vec3 gfAmbientEarth(vec3 n)
{
    // Use unattenuated celestial irradiance for this diffuse approximation.
    float mu = dot(n, sun_world);
    vec3 source = mu >= 0.0 ? light_color : moon_color;
    vec3 diffuse = source * (abs(mu) / PI);
#ifdef GF_EARTH_STAR_REFLECTION
    // Cosine-weighted sampling cancels the Lambertian 1/pi for stars.
    // Only evaluated in the small environment caches, never per screen pixel.
    const uint samples = 16u;
    vec3 stars = vec3(0.0);
    for (uint i = 0u; i < samples; ++i)
        stars += gfStarRadiance(HammersleyCosHemisphereDir(i, samples, n));
    diffuse += stars / float(samples);
#endif
    return gfEarthMeanAlbedo * diffuse;
}
#endif

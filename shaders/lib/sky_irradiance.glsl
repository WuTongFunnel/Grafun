#ifndef GF_SKY_IRRADIANCE_GLSL
#define GF_SKY_IRRADIANCE_GLSL
uniform sampler2D gfSkyIrradianceTex;

// Cosine-integrated upper hemisphere per unit incident irradiance.
// The two discs are excluded. Match the endpoint grid in tools/sky.
vec3 gfSkyIrradiance(float mu, float radius)
{
    vec2 q = vec2(0.5 * mu + 0.5, sqrt(max(0.0, (radius - MC_r) / MC_atom_height)));
    vec2 uv = (clamp(q, 0.0, 1.0) * 1023.0 + 0.5) / 1024.0;
    vec3 E = light_color * textureLod(gfSkyIrradianceTex, uv, 0.0).rgb;
#if MOONLIGHT_BRIGHTNESS != 0
    E += moon_color * textureLod(gfSkyIrradianceTex, vec2(1.0 - uv.x, uv.y), 0.0).rgb;
#endif
    return E;
}

// Irradiance incident on the virtual sphere. Direct beams cross the air once.
vec3 gfEarthIrradiance(float mu)
{
    float cosine = abs(mu);
    vec4 tau = opticalDepthColor(cosine, MC_r);
    vec3 T = exp(-tau.rgb - tau.a - gfOzoneAt(cosine, MC_r));
    return gfSkyIrradiance(mu, MC_r) + (mu >= 0.0 ? light_color : moon_color) * cosine * T;
}
#endif

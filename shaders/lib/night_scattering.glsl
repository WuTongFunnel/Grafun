// Offline RGB32F atlas. The two sides of the horizon use disjoint
// texel centers so ground and sky paths never filter across the limb.
uniform sampler2D gfNightScattering;
vec3 gfNightRay(vec3 startPos, vec3 dir, bool includeGlow)
{
    vec3 radial = startPos - earth_core_position;
    float r = clamp(length(radial), MC_r, MC_ar);
    float mu = clamp(dot(normalize(radial), dir), -1.0, 1.0);
    float horizon = -sqrt((r - MC_r) * (r + MC_r)) / r;
    bool ground = mu < horizon;
    float x = (mu - horizon) / ((ground ? -1.0 : 1.0) - horizon);
    float y = (r - MC_r) / MC_atom_height;
    vec2 uv = (vec2(ground ? 0.5 : 128.5, 0.5)
             + 127.0 * sqrt(clamp(vec2(x,y), 0.0, 1.0))) / 256.0;
    vec3 result = textureLod(gfNightScattering, uv, 0.0).rgb;
#if defined(AIRGLOW) && defined(GF_AIRGLOW_SCATTERING) && AIRGLOW_BRIGHTNESS != 0
    if (includeGlow) result += textureLod(gfNightScattering, uv + vec2(0.0, 0.5), 0.0).rgb
            * (float(AIRGLOW_BRIGHTNESS) / 100.0);
#endif
    // Offline atlas was baked in the reference radiance units.
    return result * (GF_SCENE_LIGHT_SCALE / GF_REFERENCE_LIGHT_SCALE);
}

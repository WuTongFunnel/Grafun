// Optical metadata only. Keep the measured water level and optical path
// unbiased. Occlusion is evaluated separately by the shadow query.
bool gfWaterShadowMarker(vec2 uv, out vec4 caster, out float entry)
{
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0))))
        return false;
    ivec2 pixel = ivec2(uv * vec2(textureSize(shadowtex0, 0)));
    entry = texelFetch(shadowtex0, pixel, 0).r;
    if (entry >= texelFetch(shadowtex1, pixel, 0).r) return false;
    caster = texelFetch(shadowcolor0, pixel, 0);
    return caster.a > 0.75;
}

bool gfWaterShadowEntry(vec4 clip, out vec4 caster, out float rayLength)
{
    if (clip.w <= 0.0) return false;
    vec3 uvz = 0.5 * distortShadowClipPos(clip.xyz) / clip.w + 0.5;
    if (uvz.z < 0.0 || uvz.z >= 1.0) return false;
    float entry;
    if (!gfWaterShadowMarker(uvz.xy, caster, entry) || entry >= uvz.z) return false;
    rayLength = (uvz.z - entry) * gfShadowDepthRange();
    return true;
}

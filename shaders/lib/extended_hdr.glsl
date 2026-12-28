#ifndef GF_EXTENDED_HDR_GLSL
#define GF_EXTENDED_HDR_GLSL
// Preserve all ordinary FP16 radiance exactly. Only encode highlights above 8192.
// A half float's largest finite code can represent around 2.2e12 scene units.
const float gfHdrKnee = 8192.0;
const float gfHdrLogScale = 2048.0;
#ifdef GF_EXTENDED_HDR
const float gfHdrHistoryTag = 1.0;
#else
const float gfHdrHistoryTag = 2.0;
#endif
vec3 gfHdrEncode(vec3 rgb)
{
#ifndef GF_EXTENDED_HDR
    return clamp(rgb, vec3(-65504.0), vec3(65504.0));
#else
    vec3 a = abs(rgb);
    if (all(lessThanEqual(a, vec3(gfHdrKnee)))) return rgb;
    vec3 compressed = gfHdrKnee + gfHdrLogScale * log2(max(a / gfHdrKnee, vec3(1.0)));
    return sign(rgb) * mix(a, min(compressed, vec3(65504.0)), greaterThan(a, vec3(gfHdrKnee)));
#endif
}
vec3 gfHdrDecode(vec3 rgb)
{
#ifndef GF_EXTENDED_HDR
    return rgb;
#else
    vec3 a = abs(rgb);
    if (all(lessThanEqual(a, vec3(gfHdrKnee)))) return rgb;
    vec3 expanded = gfHdrKnee * exp2(clamp((a - gfHdrKnee) / gfHdrLogScale, vec3(0.0), vec3(28.0)));
    return sign(rgb) * mix(a, expanded, greaterThan(a, vec3(gfHdrKnee)));
#endif
}
vec4 gfHdrFetch(sampler2D tex, ivec2 p, int lod)
{
    vec4 v = texelFetch(tex, p, lod);
    v.rgb = gfHdrDecode(v.rgb);
    return v;
}
// Interpolate decoded radiance, never the nonlinear highlight code.
vec4 gfHdrSample(sampler2D tex, vec2 uv, float lod)
{
#ifndef GF_EXTENDED_HDR
    return textureLod(tex, uv, lod);
#else
    ivec2 size = textureSize(tex, int(lod));
    vec2 p = uv * vec2(size) - 0.5;
    ivec2 b = ivec2(floor(p));
    vec2 f = fract(p);
    ivec2 lo = clamp(b, ivec2(0), size - 1);
    ivec2 hi = clamp(b + 1, ivec2(0), size - 1);
    vec4 a = gfHdrFetch(tex, lo, int(lod));
    vec4 c = gfHdrFetch(tex, ivec2(hi.x, lo.y), int(lod));
    vec4 d = gfHdrFetch(tex, ivec2(lo.x, hi.y), int(lod));
    vec4 e = gfHdrFetch(tex, hi, int(lod));
    return mix(mix(a,c,f.x), mix(d,e,f.x), f.y);
#endif
}
// Scene HDR uses the same compact highlight encoding as reflection and history.
vec3 gfSceneHdrEncode(vec3 rgb)
{
    return gfHdrEncode(rgb);
}
vec4 gfSceneHdrFetch(sampler2D tex, ivec2 p, int lod)
{
    return gfHdrFetch(tex,p,lod);
}
vec4 gfSceneHdrSample(sampler2D tex, vec2 uv, float lod)
{
    return gfHdrSample(tex,uv,lod);
}
#endif
#ifndef GRAFUN_DISTANT_HORIZONS_GLSL
#define GRAFUN_DISTANT_HORIZONS_GLSL

// The entire extension is excluded from the original non-DH programs.
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjection;
uniform mat4 dhProjectionInverse;

// dhDepthTex1 is already declared in 00_globals.glsl.
// Native and DH depth have DIFFERENT near/far planes. Never compare their raw
// values or unproject DH depth with gbufferProjectionInverse.
vec3 gfDhViewPosition(vec2 uv, float depth)
{
    vec4 p = dhProjectionInverse * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
    return p.xyz / p.w;
}

// Depth-only callers need just the Z/W row of the inverse projection.
float gfDhViewZ(vec2 uv, float depth)
{
    float ndcZ = depth * 2.0 - 1.0;
    float w = dhProjectionInverse[2][3] * ndcZ + dhProjectionInverse[3][3];
    return (dhProjectionInverse[2][2] * ndcZ + dhProjectionInverse[3][2]) / w;
}

vec3 gfDhPlayerPosition(vec2 uv, float depth)
{
    return (gbufferModelViewInverse * vec4(gfDhViewPosition(uv, depth), 1.0)).xyz;
}

float gfNativeViewZ(vec2 uv, float depth)
{
    float ndcZ = depth * 2.0 - 1.0;
    float w = gbufferProjectionInverse[2][3] * ndcZ + gbufferProjectionInverse[3][3];
    return (gbufferProjectionInverse[2][2] * ndcZ + gbufferProjectionInverse[3][2]) / w;
}

bool gfDhOpaqueAt(vec2 uv)
{
    // Native opaque geometry renders AFTER DH terrain and owns this G-buffer.
    return textureLod(depthtex1, uv, 0.0).r == 1.0
        && textureLod(dhDepthTex1, uv, 0.0).r < 1.0;
}

// Resolve only the visible depth for screen-space ray queries.
float gfDhFrontDepthAt(ivec2 pixel, out bool distant)
{
    float native0 = texelFetch(depthtex0, pixel, 0).r;
    float native1 = texelFetch(depthtex1, pixel, 0).r;
    distant = false;
    if (native0 != native1) return native0;
    float distant0 = texelFetch(dhDepthTex0, pixel, 0).r;
    if (distant0 == 1.0) return native0;
    if (native0 == 1.0) {
        distant = true;
        return distant0;
    }
    float distant1 = texelFetch(dhDepthTex1, pixel, 0).r;
    if (distant0 == distant1) {
        distant = false;
        return native0;
    }
    distant = gfDhViewZ(vec2(0.0), distant0) > gfNativeViewZ(vec2(0.0), native0);
    return distant ? distant0 : native0;
}

bool gfDhOpaqueSky(vec2 uv)
{
    return textureLod(depthtex1, uv, 0.0).r == 1.0
        && textureLod(dhDepthTex1, uv, 0.0).r == 1.0;
}

bool gfDhFrontSky(vec2 uv)
{
    return textureLod(depthtex0, uv, 0.0).r == 1.0
        && textureLod(dhDepthTex0, uv, 0.0).r == 1.0;
}

// DH receivers may lie beyond the native camera radius and still project
// inside the shared shadow map. Decide from projected coordinates, not radial
// camera distance, so distant LOD terrain can receive native/DH caster shadows.
vec3 gfDhReceiveShadow(vec4 clip, GfShadowReceiver receiver)
{
    if (clip.w <= 1e-7) return vec3(1.0);
    vec3 ndc = distortShadowClipPos(clip.xyz) / clip.w;
    if (any(greaterThanEqual(abs(ndc), vec3(0.98)))) return vec3(1.0);
    vec3 shadow = gfReceiverShadow(clip, receiver);
    return shadow;
}

// Additional lens occlusion from visible DH mountains. Existing native
// shadow/lens calculations remain in place.
float gfDhSkyVisibility(vec2 uv)
{
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) return 1.0;
    return gfDhOpaqueAt(uv) ? 0.0 : 1.0;
}
#endif
#endif

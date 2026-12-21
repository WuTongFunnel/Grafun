#ifndef GRAFUN_PREJITTER3D_GLSL
#define GRAFUN_PREJITTER3D_GLSL

#include "/lib/00_globals.glsl"
#include "/lib/11_TAA.glsl"

#ifdef TAA
#ifdef GRAFUN_VERTEX_STAGE

// The main triangle remains the only rasterized triangle. Store P/w and 1/w
// as noperspective data so the fragment stage can evaluate the original
// perspective-correct 3D interpolation at an arbitrary screen-space offset.
noperspective out vec4 gfPreJitter3DOverW;

vec3 gfCartesianPosition(vec4 p)
{
    return abs(p.w) > 1e-7 ? p.xyz / p.w : p.xyz;
}

vec3 gfBuildWorldPosition(vec4 viewPosition)
{
    return gfCartesianPosition(gbufferModelViewInverse * viewPosition);
}

vec3 gfBuildViewPosition(vec4 viewPosition)
{
    return gfCartesianPosition(viewPosition);
}

void gfStorePreJitter3D(vec3 position, float clipW)
{
    float safeW = abs(clipW) > 1e-7
        ? clipW
        : (clipW < 0.0 ? -1e-7 : 1e-7);
    gfPreJitter3DOverW = vec4(position, 1.0) / safeW;
}

#else

// noperspective data is affine in screen space. Its x/y derivatives let us
// evaluate the exact perspective-correct varying at an arbitrary pixel offset,
// without interpolateAtOffset's implementation-dependent offset range.
noperspective in vec4 gfPreJitter3DOverW;

vec2 gfReadPreviousFrameJitter()
{
#ifdef TAA
    // GBuffer runs before composite7 overwrites (5,1), so this is Jp.
    vec4 state = texelFetch(colortex14, ivec2(5, 1), 0);
    return state.a > 0.5 ? state.rg : vec2(0.0);
#else
    return vec2(0.0);
#endif
}

vec3 gfSamplePreJitter3D()
{
    vec2 offsetPixels = vec2(0.0);
#ifdef TAA
    vec2 previousJitter = gfReadPreviousFrameJitter();

    // Current raster position is shifted by Jc. We need the point whose
    // unjittered projection is N-Jp, so sample the current triangle at
    // N + Jc - Jp. Jitter values are in NDC units; convert to pixels.
    offsetPixels = (djlitter - previousJitter)
        * 0.5 * vec2(viewWidth, viewHeight);
#endif

    // q(x,y) = (P(x,y)/w(x,y), 1/w(x,y)) is affine in screen space.
    // Evaluate q at the desired offset, then divide xyz by w to recover the
    // exact perspective-correct 3D point on this triangle's interpolation plane.
    // Combine small corrections before rounding against the larger base.
    precise vec4 dq = fma(dFdx(gfPreJitter3DOverW), vec4(offsetPixels.x),
                          dFdy(gfPreJitter3DOverW) * offsetPixels.y);
    precise vec4 q = gfPreJitter3DOverW + dq;

    if (abs(q.w) > 1e-7)
        return q.xyz / q.w;

    return vec3(0.0);
}

#endif // GRAFUN_VERTEX_STAGE
#endif // TAA

#endif // GRAFUN_PREJITTER3D_GLSL

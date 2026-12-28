#version 450 compatibility
#define GF_FULLSCREEN_JITTER 1
#include "/lib/function.glsl"

#if defined(GF_AUTO_WHITE_BALANCE) && GF_WHITE_BALANCE_TYPE == 3
#include "/lib/white_card.glsl"
#endif
uniform float nightVision;
in vec2 texcoord;


/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 color;


#include "/lib/meter_reduce.glsl"
uniform sampler2D cSampler2;

void main()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);

    // Preserve the rest of the small colortex14 cache.
    color = texelFetch(colortex14, pixel, 0);

#ifdef GF_AUTO_WHITE_BALANCE
    if (all(equal(pixel, ivec2(7, 1)))) {
#if GF_WHITE_BALANCE_TYPE == 3
        vec3 target = gfWhiteCardTarget(texelFetch(cSampler2, ivec2(7, 0), 0).rgb);
#else
        vec3 target = gfWhiteTarget();
#endif
        bool valid = frameCounter > 0 && color.a == 1.0 &&
                     all(greaterThanEqual(color.rgb, vec3(0.0))) &&
                     all(lessThan(color.rgb, vec3(14.0)));
        if (any(greaterThan(target, vec3(0.0)))) {
            vec3 adapted = valid ? mix(color.rgb, target, float(EXPOSURE_ADAPTATION) / 100.0) : target;
            color = vec4(adapted, 1.0);
        } else if (!valid) {
            color = vec4(1.0, 1.0, 1.0, 0.0);
        }
        return;
    }
#endif

#ifdef TAA
    // Snapshot the previous frame's saved jitter before replacing (5,1)
    // with this frame's jitter. Composite9 reads this snapshot at (6,1).
    if (pixel.x == 6 && pixel.y == 1)
    {
        color = texelFetch(colortex14, ivec2(5, 1), 0);
        return;
    }

    // Current frame's jitter becomes the next frame's preJitter source.
    if (pixel.x == 5 && pixel.y == 1)
    {
        color = vec4(djlitter, gfHdrHistoryTag, 1.0);
        return;
    }
#endif

#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
    // One-frame-delayed histogram auto exposure shared by Filmic, ACES and AgX.
    // colortex14(4,1).a is applied by composite9 in THIS frame.
    // colortex14(4,1).r stores the exposure calculated for the NEXT frame.
    if (pixel.x == 4 && pixel.y == 1)
    {
        vec4 exposureState = texelFetch(
            colortex14, ivec2(4, 1), 0
        );
        float previousPendingExposure = exposureState.r;

        float logHistogram = gfMeterLogAverage();

        // Promote the previous frame's result for use by this frame's composite9.
        color.a = previousPendingExposure;

        // Measure this frame now, but only make its exposure available next frame.
        // On first use, seed the pending value directly to avoid a long startup ramp.
        if (exposureState.g < 0.5 || exposureState.b != sunk)
        {
            color.r = logHistogram;
            color.a = logHistogram;
            color.b = sunk;
            color.g = 1.0;
        }
        else
        {
#if EXPOSURE_ADAPTATION == 3
            color.r = 0.03 * logHistogram + 0.97 * previousPendingExposure;
#else
            float adaptation = float(EXPOSURE_ADAPTATION) / 100.0;
            color.r = mix(previousPendingExposure, logHistogram, adaptation);
#endif
        }
    }
#endif // GRAFUN_CAMERA_AUTO_EXPOSURE
}

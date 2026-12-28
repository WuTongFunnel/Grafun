#version 450 compatibility
#include "/lib/function.glsl"

in vec2 texcoord;
#ifdef GF_AUTO_WHITE_BALANCE
flat in vec3 gfWhiteGain;
#endif
layout(location = 0) out vec4 color;

// Camera path: Unreal-style Filmic curve.
// This is a Filmic tone curve only: no GTA-style color grading, no LUT,
// no added bloom, and no second camera-exposure operation.
// Camera exposure is already applied upstream by composite9.
// The -0.5 EV offset keeps 18% gray close to the previous Grafun ACES output.
#if GRAFUN_VIEW_MODE == 0
#ifndef GF_FILMIC_SLOPE
#define GF_FILMIC_SLOPE 0.88
#endif
#ifndef GF_FILMIC_TOE
#define GF_FILMIC_TOE 0.55
#endif
#ifndef GF_FILMIC_SHOULDER
#define GF_FILMIC_SHOULDER 0.26
#endif
#ifndef GF_FILMIC_BLACK_CLIP
#define GF_FILMIC_BLACK_CLIP 0.0
#endif
#ifndef GF_FILMIC_WHITE_CLIP
#define GF_FILMIC_WHITE_CLIP 0.04
#endif
#ifndef GF_FILMIC_EXPOSURE_EV
#define GF_FILMIC_EXPOSURE_EV -0.5
#endif

// Linear Rec.709/sRGB <-> ACES AP1 working primaries.
// These transforms are part of the Filmic working-space conversion,
// not a creative color grade.
const mat3 gfLinearSRGBToAP1 = mat3(
     0.6130974,  0.0701937,  0.0206156,
     0.3395231,  0.9163539,  0.1095698,
     0.0473795,  0.0134524,  0.8698146
);
const mat3 gfAP1ToLinearSRGB = mat3(
     1.70505097, -0.13025637, -0.02400337,
    -0.62179200,  1.14080469, -0.12896901,
    -0.08325897, -0.01054832,  1.15297238
);

float gfFilmicCurve(float x)
{
    if (x <= 0.0)
        return 0.0;

    const float slope = GF_FILMIC_SLOPE;
    const float toe = GF_FILMIC_TOE;
    const float shoulder = GF_FILMIC_SHOULDER;
    const float blackClip = GF_FILMIC_BLACK_CLIP;
    const float whiteClip = GF_FILMIC_WHITE_CLIP;

    float toeScale = 1.0 + blackClip - toe;
    float shoulderScale = 1.0 + whiteClip - shoulder;

    // Preserve 18% linear gray as the curve's reference match.
    const float inMatch = 0.18;
    const float outMatch = 0.18;

    float toeMatch;
    if (toe > 0.8)
    {
        toeMatch = (1.0 - toe - outMatch) / slope
                 + log2(inMatch) * 0.30102999566;
    }
    else
    {
        float bt = (outMatch + blackClip) / toeScale - 1.0;
        bt = clamp(bt, -0.99999, 0.99999);
        toeMatch = log2(inMatch) * 0.30102999566
                 - 0.5 * log((1.0 + bt) / (1.0 - bt))
                 * (toeScale / slope);
    }

    float straightMatch = (1.0 - toe) / slope - toeMatch;
    float shoulderMatch = shoulder / slope - straightMatch;
    float logColor = log2(max(x, 1e-8)) * 0.30102999566;

    float straightColor = slope * (logColor + straightMatch);
    float toeExp = clamp(
        (-2.0 * slope / toeScale) * (logColor - toeMatch),
        -80.0, 80.0
    );
    float shoulderExp = clamp(
        (2.0 * slope / shoulderScale) * (logColor - shoulderMatch),
        -80.0, 80.0
    );

    float toeColor = -blackClip
                   + (2.0 * toeScale) / (1.0 + exp(toeExp));
    float shoulderColor = (1.0 + whiteClip)
                        - (2.0 * shoulderScale)
                        / (1.0 + exp(shoulderExp));

    float fromToe = (logColor < toeMatch) ? toeColor : straightColor;
    float fromShoulder = (logColor > shoulderMatch)
                       ? shoulderColor : straightColor;

    float matchSpan = shoulderMatch - toeMatch;
    float t = abs(matchSpan) > 1e-6
            ? clamp((logColor - toeMatch) / matchSpan, 0.0, 1.0)
            : 0.0;

    if (shoulderMatch < toeMatch)
        t = 1.0 - t;

    // Smoothly join toe, linear section, and shoulder.
    t = t * t * (3.0 - 2.0 * t);

    return clamp(mix(fromToe, fromShoulder, t), 0.0, 1.0);
}

vec3 gfCameraFilmic(vec3 hdr)
{
    // Preserve upstream camera exposure; retain Grafun's TONEMAP_GAIN.
    vec3 c = max(
        hdr * (TONEMAP_GAIN * exp2(GF_FILMIC_EXPOSURE_EV)),
        vec3(0.0)
    );

    // Evaluate the Filmic curve in AP1.
    c = max(gfLinearSRGBToAP1 * c, vec3(0.0));
    c = vec3(
        gfFilmicCurve(c.r),
        gfFilmicCurve(c.g),
        gfFilmicCurve(c.b)
    );

    // Return linear display-primary RGB. No additional saturation grade.
    return clamp(gfAP1ToLinearSRGB * c, vec3(0.0), vec3(1.0));
}
#endif


#if GRAFUN_VIEW_MODE == 2
// AgX analytical view transform (MIT-licensed GLSL implementation).
// Input: linear BT.709 RGB. The AgX transform returns display-encoded BT.709;
// decode it back to linear so Grafun's shared adjustments/output encoding remain
// in the same place as the other camera tone mappers.
vec3 gfAgXCurve3(vec3 v)
{
    const float threshold = 0.6060606060606061;
    const float aUp = 69.86278913545539;
    const float aDown = 59.507875;
    const float bUp = 13.0 / 4.0;
    const float bDown = 3.0;
    const float cUp = -4.0 / 13.0;
    const float cDown = -1.0 / 3.0;

    vec3 mask = step(v, vec3(threshold));
    vec3 a = mix(vec3(aUp), vec3(aDown), mask);
    vec3 b = mix(vec3(bUp), vec3(bDown), mask);
    vec3 c = mix(vec3(cUp), vec3(cDown), mask);
    return 0.5 + ((-2.0 * threshold) + 2.0 * v)
         * pow(1.0 + a * pow(abs(v - threshold), b), c);
}

vec3 gfAgXFitted(vec3 hdr)
{
    const float minEV = -12.473931188332413;
    const float maxEV = 4.026068811667588;
    const float dynamicRange = maxEV - minEV;

    // BT.709 inset/outset matrices from the MIT-licensed minimal AgX GLSL port.
    const mat3 agxMat = mat3(
        0.8424010709504686, 0.04240107095046854, 0.04240107095046854,
        0.07843650156180276, 0.8784365015618028, 0.07843650156180276,
        0.0791624274877287, 0.0791624274877287, 0.8791624274877287
    );
    const mat3 agxMatInv = mat3(
        1.1969986613119143, -0.053001338688085674, -0.053001338688085674,
       -0.09804562695225345, 1.1519543730477466, -0.09804562695225345,
       -0.09895303435966087, -0.09895303435966087, 1.151046965640339
    );

    // Avoid log2(0) and negative-channel artifacts before the inset transform.
    vec3 c = max(hdr, vec3(2e-10));
    c = agxMat * c;
    vec3 logC = log2(max(c, vec3(2e-10))) / dynamicRange
              - vec3(minEV / dynamicRange);
    vec3 toneC = clamp(logC, vec3(0.0), vec3(1.0));
    vec3 encoded = agxMatInv * gfAgXCurve3(toneC);

    // The reference implementation returns BT.709 display-encoded values.
    // Convert to linear RGB for Grafun's common post-tonemap adjustment stage.
    return pow(max(encoded, vec3(0.0)), vec3(2.2));
}
#endif


#if GRAFUN_VIEW_MODE == 1
// ACES fitted tone mapper (Narkowicz approximation).
// Input and output are linear display-primary RGB.
vec3 gfACESFitted(vec3 hdr)
{
    vec3 x = max(hdr, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;

    return clamp(
        (x * (a * x + b)) /
        max(x * (c * x + d) + e, vec3(1e-8)),
        vec3(0.0),
        vec3(1.0)
    );
}
#endif


// -----------------------------------------------------------------------------
// Shared basic post-processing: all tone-mapping modes use identical controls.
// Exposure is shared by all tone-mapping modes.
// -----------------------------------------------------------------------------
vec3 gfApplySharedImageAdjustments(vec3 linearDisplayRGB)
{
    vec3 c = max(linearDisplayRGB, vec3(0.00));

    // Temperature: warm <-> cool, applied as linear-light channel gains.
    if (GRAFUN_IMAGE_TEMPERATURE != 0.00) {
        float warmGain = exp2(GRAFUN_IMAGE_TEMPERATURE * 0.20);
        c *= vec3(warmGain, 1.00, 1.00 / warmGain);
    }

    // iPhone-style Tint: green <-> magenta, not HSV hue rotation.
    // Positive values move toward magenta (R+B); negative values toward green.
    // Apply in linear RGB as a white-balance gain and normalize the gains so
    // a neutral gray keeps its luminance instead of becoming brighter/darker.
    if (GRAFUN_IMAGE_TINT != 0.00) {
        float tintGain = exp2(GRAFUN_IMAGE_TINT * 0.20);
        vec3 tintGains = vec3(tintGain, 1.00 / tintGain, tintGain);
        const vec3 tintLumaWeights = vec3(0.2126, 0.7152, 0.0722);
        float neutralTintY = dot(tintGains, tintLumaWeights);
        c *= tintGains / max(neutralTintY, 1e-6);
    }

    // Neutral at 1.00; preserve the existing linear 18% gray pivot.
    if (GRAFUN_IMAGE_CONTRAST != 1.00)
        c = vec3(0.18) + (c - vec3(0.18)) * GRAFUN_IMAGE_CONTRAST;

    return clamp(c, vec3(0.00), vec3(1.00));
}

// Perceptually stronger natural vibrance in display-encoded RGB.
// HSV-style saturation remap preserves hue and peak brightness. Unlike the
// previous 0.50 * weight multiplier, -3.00..3.00 is visually responsive.
// A highly saturated color (S near 1) is naturally protected; gray stays gray.
vec3 gfApplyNaturalVibrance(vec3 displayRGB)
{
    vec3 c = clamp(displayRGB, vec3(0.00), vec3(1.00));

    // Exactly preserve the original image when the slider is neutral.
    if (abs(GRAFUN_IMAGE_VIBRANCE) < 0.00001)
        return c;

    float high = max(c.r, max(c.g, c.b));
    float low = min(c.r, min(c.g, c.b));
    float chroma = high - low;

    // Black and achromatic grays have no hue/chroma to adjust.
    if (high <= 0.00001 || chroma <= 0.00001)
        return c;

    float saturation = clamp(chroma / high, 0.00, 1.00);
    float strength = exp2(GRAFUN_IMAGE_VIBRANCE);

    // Strength > 1 increases less-saturated colors strongly; near-maximal
    // saturation approaches 1 asymptotically without changing the hue.
    // Strength < 1 desaturates gradually. Both are symmetric around 0.00.
    float adjustedSaturation = 1.00 - pow(
        max(1.00 - saturation, 0.00), strength
    );

    float chromaScale = adjustedSaturation / max(saturation, 0.00001);
    return clamp(vec3(high) - (vec3(high) - c) * chromaScale,
                 vec3(0.00), vec3(1.00));
}


// Robust global hue rotation in display-encoded RGB.
// GRAFUN_IMAGE_TINT: -1.0..1.0 maps to -180..+180 degrees.
// The conversion is explicit by HSV sector: no negative RGB intermediates,
// no signed modulo ambiguity, and neutral colors remain exactly unchanged.
// Brightness is part of the unified display pipeline. Scene and all glow
// contributions are combined in HDR before this function is evaluated.
vec3 gfApplyBrightness(vec3 displayRGB)
{
    // The control UI works in display RGB, but luminance is a physical
    // quantity and must be measured from linear-light Rec.709 values.
    vec3 encoded = clamp(displayRGB, vec3(0.00), vec3(1.00));

    if (abs(GRAFUN_IMAGE_BRIGHTNESS) < 0.00001)
        return encoded;

    vec3 linearRGB = pow(encoded, vec3(2.20));
    const vec3 lumaWeights = vec3(0.2126, 0.7152, 0.0722);
    float Y = clamp(dot(linearRGB, lumaWeights), 0.00, 1.00);

    float exponent = exp2(-0.50 * GRAFUN_IMAGE_BRIGHTNESS);
    float adjustedY = pow(max(Y, 1e-6), exponent);
    float scale = adjustedY / max(Y, 1e-6);
    vec3 adjusted = linearRGB * scale;

    // Preserve chromaticity when the luminance lift would exceed display white.
    float peak = max(adjusted.r, max(adjusted.g, adjusted.b));
    if (peak > 1.00)
    {
        float chromaScale = clamp(
            (1.00 - adjustedY) / max(peak - adjustedY, 1e-6),
            0.00,
            1.00
        );
        adjusted = vec3(adjustedY)
                 + (adjusted - vec3(adjustedY)) * chromaScale;
    }

    adjusted = clamp(adjusted, vec3(0.00), vec3(1.00));
    return pow(adjusted, vec3(1.00 / 2.20));
}

// Unified HDR-to-display pipeline. Bloom and sun/moon halo must already be
// included in hdr before tone mapping and image adjustments.
vec3 gfRenderDisplayRGB(vec3 hdr)
{
#ifdef GF_AUTO_WHITE_BALANCE
    hdr *= gfWhiteGain;
#endif
    hdr = max(hdr, vec3(0.00));

#if GRAFUN_VIEW_MODE == 3
    // HDR passthrough: preserve scene-linear values above 1.0.
    // The common final output stage still applies the requested Gamma 2.2.
    return hdr;
#else
    vec3 mapped;

#if GRAFUN_VIEW_MODE == 4
    // Per-channel sensor saturation precedes the RGB knee.
#ifdef GRAFUN_CAMERA_SENSOR_CLAMP
    hdr = min(hdr, vec3(GRAFUN_CAMERA_CLIP_LEVEL));
#endif
    float kneeStart = clamp(GRAFUN_CAMERA_KNEE_START, 0.0, 1.0);
#ifdef GRAFUN_CAMERA_KNEE_PER_CHANNEL
    float span = 1.0 - kneeStart;
    vec3 excess = max(hdr - vec3(kneeStart), vec3(0.0));
    mapped = min(hdr, vec3(kneeStart)) + span *
        (vec3(1.0) - exp(-excess / max(span, 1e-6)));
#else
    float peak = max(hdr.r, max(hdr.g, hdr.b));
    mapped = hdr;
    if (peak > kneeStart)
    {
        float span = 1.0 - kneeStart;
        float compressedPeak = kneeStart + span *
            (1.0 - exp(-(peak - kneeStart) / max(span, 1e-6)));
        mapped *= compressedPeak / peak;
    }
#endif
#elif GRAFUN_VIEW_MODE == 0
    mapped = gfCameraFilmic(hdr);
#elif GRAFUN_VIEW_MODE == 1
    mapped = gfACESFitted(hdr);
#else // GRAFUN_VIEW_MODE == 2: AgX
    mapped = gfAgXFitted(hdr);
#endif

    // All SDR view modes, including Digital Camera, now share the same
    // linear-light temperature/tint/contrast stage and display-domain controls.
    mapped = gfApplySharedImageAdjustments(mapped);
    // Both display-domain controls are exact no-ops. Skip the sRGB round
    // trip; the final output stage applies the single required gamma.
    // Constants make this branch fold away at shader compile time.
    if (abs(GRAFUN_IMAGE_BRIGHTNESS) < 0.00001 &&
        abs(GRAFUN_IMAGE_VIBRANCE) < 0.00001)
        return clamp(mapped, vec3(0.00), vec3(1.00));

    vec3 displayRGB = pow(
        clamp(mapped, vec3(0.00), vec3(1.00)),
        vec3(1.00 / 2.20)
    );

    displayRGB = gfApplyBrightness(displayRGB);
    displayRGB = gfApplyNaturalVibrance(displayRGB);

    // Return to linear-light RGB for sharpening and the single final Gamma stage.
    return pow(
        clamp(displayRGB, vec3(0.00), vec3(1.00)),
        vec3(2.20)
    );
#endif // GRAFUN_VIEW_MODE != 3
}

#ifdef Bloom
#include "/lib/20_bloom.glsl"
#endif

vec3 gfGetCombinedHDR(vec2 uv)
{
    vec3 scene = max(textureLod(colortex0, uv, 0.0).rgb, vec3(0.0));
#ifdef Bloom
    vec3 glow = gfBloomTent9(colortex4, uv, 2);
    scene = mix(scene, glow, BLOOM_INTENSITY);
#endif
    return scene + max(textureLod(colortex12, uv, 0.0).rgb, vec3(0.0));
}

// Four-tap edge-aware unsharp mask samples the complete image, including Bloom.
vec3 gfSampleDisplayRGB(vec2 uv)
{
    vec2 halfTexel = 0.50 / max(vec2(viewWidth, viewHeight), vec2(1.00));
    vec2 safeUV = clamp(uv, halfTexel, vec2(1.00) - halfTexel);
    return gfRenderDisplayRGB(gfGetCombinedHDR(safeUV));
}

#ifdef GF_OUTPUT_DITHER
uint gfOutputDitherHash(uint value)
{
    value = value * 747796405u + 2891336453u;
    uint word = ((value >> ((value >> 28u) + 4u)) ^ value) * 277803737u;
    return (word >> 22u) ^ word;
}

float gfOutputDitherNoise(ivec2 pixel, uint channel)
{
    uint seed = uint(pixel.x) * 0x9e3779b9u
              ^ uint(pixel.y) * 0x85ebca6bu
              ^ channel * 0xc2b2ae35u;
    return float(gfOutputDitherHash(seed) >> 8u) * (1.0 / 16777216.0) - 0.5;
}
#endif

void main()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);

#ifdef DEBUG_SPACE_LIMB_MASK
    // Left third: bypass all scene buffers, TAA, exposure, bloom and tone
    // mapping. Compare the mathematical silhouette against the middle third
    // (same mask through post-processing) and the ordinary right third.
    if (gfCameraRadius >= MC_ar && texcoord.x < 1.0/3.0) {
        dvec2 uv = dvec2(gl_FragCoord.xy) / dvec2(double(viewWidth), double(viewHeight));
        dvec4 clip = dvec4(2.0 * uv - 1.0, 1.0, 1.0);
        dvec4 view = dmat4(gbufferProjectionInverse) * clip;
        dvec3 ray = normalize(dmat3(mat3(gbufferModelViewInverse)) * view.xyz);
        if (view.w < 0.0) ray = -ray;
        dvec3 offset = -dvec3(earth_core_position) / double(MC_r);
        dvec3 transverse = cross(offset, ray);
        bool hit = dot(transverse, transverse) <= 1.0 && dot(offset, ray) < 0.0;
        color = vec4(hit ? vec3(0.35,0.8,0.35) : vec3(0.015), 1.0);
        return;
    }
#endif
    // Combine scene, Bloom, and sun/moon halo in HDR before any display
    // mapping or image adjustment. There is no separate glow reconstruction.
    vec3 combinedHDR = max(texelFetch(colortex0, pixel, 0).rgb, vec3(0.0));
#ifdef Bloom
    vec3 glow = gfBloomTent9(colortex4, texcoord, 2);
    combinedHDR = mix(combinedHDR, glow, BLOOM_INTENSITY);
#endif
    combinedHDR += max(texelFetch(colortex12, pixel, 0).rgb, vec3(0.0));
    vec3 center = gfRenderDisplayRGB(combinedHDR);

    if (GRAFUN_IMAGE_SHARPNESS > 0.0001)
    {
        vec2 pixel = 1.00 / max(vec2(viewWidth, viewHeight), vec2(1.00));

        vec3 north = gfSampleDisplayRGB(texcoord + vec2(0.00, pixel.y));
        vec3 south = gfSampleDisplayRGB(texcoord - vec2(0.00, pixel.y));
        vec3 east  = gfSampleDisplayRGB(texcoord + vec2(pixel.x, 0.00));
        vec3 west  = gfSampleDisplayRGB(texcoord - vec2(pixel.x, 0.00));

        vec3 localAverage = (north + south + east + west) * 0.25;
        vec3 detail = center - localAverage;

        float edgeStrength = max(
            abs(detail.r),
            max(abs(detail.g), abs(detail.b))
        );
        float edgeMask = smoothstep(0.008, 0.035, edgeStrength);

        vec3 limitedDetail = clamp(detail, vec3(-0.10), vec3(0.10));
        center += limitedDetail * (GRAFUN_IMAGE_SHARPNESS * edgeMask);
    }

    // One unified output-gamma stage for every view mode.
    // Filmic / ACES / AgX have returned to linear after their display-domain
    // adjustment operations; HDR and Digital Camera are already linear here.
    vec3 outputRGB = pow(max(center, vec3(0.00)), vec3(1.00 / 2.20));
#ifdef GF_OUTPUT_DITHER
    vec3 dither = vec3(
        gfOutputDitherNoise(pixel, 0u),
        gfOutputDitherNoise(pixel, 1u),
        gfOutputDitherNoise(pixel, 2u)
    );
    outputRGB = max(outputRGB + dither / 255.0, vec3(0.00));
#endif
    color = vec4(outputRGB, 1.00);
}

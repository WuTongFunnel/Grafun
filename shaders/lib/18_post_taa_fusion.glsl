// Original composite10 logic executed after composite9 TAA in the same fragment.
// The bloom pyramid reads the exposed scene from colortex0 after this pass.
vec3 gfComputeSunMoonHalo() {
    // This pass writes the sun/moon bloom contributions, not an accumulated input.
    vec3 haloAccum = vec3(0.0);
#ifdef Sun_Bloom
    const float fall = 0.25;
    bool hasSunLens = any(notEqual(gfLensSunlight, vec3(0.0)));
    bool hasMoonLens = false;
#if MOONLIGHT_BRIGHTNESS > 0
    hasMoonLens = any(notEqual(gfLensMoonTransfer, vec3(0.0)));
#endif
    // The vertex stage supplies frame-uniform lens transfers. Skip all
    // per-pixel reconstruction when neither celestial halo contributes.
    if (!hasSunLens && !hasMoonLens)
        return haloAccum;

    vec3 pixel_world = normalize(gfFrontPosition(ivec2(gl_FragCoord.xy)));
    if (hasSunLens) {
        // Reconstruct the mirrored solar disc independently for each lens channel.
        // Each shape is a dimensionless weight applied to the same RGB source.
        vec2 offset = texcoord - 0.5;
        vec3 scales = vec3(GHOST_SCALE_R, GHOST_SCALE_G, GHOST_SCALE_B);
        vec3 centerRay = (gbufferProjectionInverse * vec4(0.0, 0.0, 1.0, 1.0)).xyz;
        vec3 rayDelta = (gbufferProjectionInverse * vec4(-2.0 * offset, 0.0, 0.0)).xyz;
#ifdef GF_DUAL_WATER_SHADOW
        vec3 sunDir = normalize(gfBloomSunDirection);
#else
        vec3 sunDir = sun_world;
#endif
        float radius = 2.0 * sin(radians(0.25) * 0.5);
        vec3 disc;
        for (int i = 0; i < 3; ++i) {
            vec3 ray = normalize(mat3(gbufferModelViewInverse) * (centerRay + scales[i] * rayDelta));
            float dist = length(ray - sunDir);
            float aa = max(0.5 * fwidth(dist), 1e-7);
            disc[i] = 1.0 - smoothstep(radius - aa, radius + aa, dist);
        }
        vec3 ghost = disc * (length(offset) * 0.1 * float(GHOST_INTENSITY));
        float g = HALO_MIE_G;
        float mu = clamp(dot(pixel_world, sunDir), -1.0, 1.0);
        float phaseBase = 1.0 + g*g - 2.0*g*mu;
        float phase = (1.0 - g*g) / (4.0 * PI * phaseBase * sqrt(phaseBase));

        float spikes = 0.0;
        if (dot(center_world, sunDir) >= 0.0) {
            vec2 delta = texcoord - gfSunUv;
            vec2 axis = delta * inversesqrt(max(dot(delta, delta), 1e-12));
            float vertical = pow(abs(axis.y), SPIKE_SHARPNESS);
            float diagonal = pow(abs(dot(axis, normalize(vec2(1.0)))), SPIKE_SHARPNESS);
            spikes = 0.075 * SUN_SPIKE_INTENSITY * (vertical + diagonal);
        }
        vec3 response = ghost + fall * phase * (SUN_HALO_INTENSITY + spikes);
        haloAccum += response * gfLensSunlight;
    }

#if MOONLIGHT_BRIGHTNESS > 0
    // Use the same phase and intensity as direct moonlight. Skip the
    // complete lens term at zero, including its direction normalization.
    if (hasMoonLens) {
    float haloG = HALO_MIE_G;
#if MOON_DISTANCE == 100
    vec3 moonDirection = -sun_world;
#else
    vec3 moonDirection = normalize(gfMoonCore);
#endif
    float moonMu = clamp(dot(pixel_world, moonDirection), -1.0, 1.0);
    float moonPhaseBase = 1.0 + haloG * haloG - 2.0 * haloG * moonMu;
    float miePhase = (1.0 - haloG * haloG) /
        (4.0 * PI * moonPhaseBase * sqrt(moonPhaseBase));
    vec2 deltaMoon = texcoord - gfMoonUv;
    vec2 axisMoon = deltaMoon * inversesqrt(max(dot(deltaMoon, deltaMoon), 1e-12));
    float moonSpikes = 0.0;
    if (dot(center_world, moonDirection) >= 0.0) {
        float vertical = pow(abs(axisMoon.y), SPIKE_SHARPNESS);
        float diagonal = pow(abs(dot(axisMoon, normalize(vec2(1.0)))), SPIKE_SHARPNESS);
        moonSpikes = 0.075 * MOON_SPIKE_INTENSITY * (vertical + diagonal);
    }
    haloAccum += moon_color * gfLensMoonTransfer * fall * miePhase
               * (MOON_HALO_INTENSITY + moonSpikes);
    }
#endif
     #endif
    return haloAccum;
}

#ifdef GF_PHOTON_NOISE
#if GF_PHOTON_COUNT > 0
layout(rgba16f) uniform readonly image2D gfPhotonNoiseTex;

vec3 gfSamplePhotonNoise(vec2 uv) {
    ivec2 size = imageSize(gfPhotonNoiseTex);
    if (any(lessThanEqual(size, ivec2(0)))) return vec3(0.0);
    vec2 p = clamp(uv, vec2(0.0), vec2(1.0)) * vec2(size) - 0.5;
    ivec2 lo = ivec2(floor(p));
    ivec2 hi = min(lo + 1, size - 1);
    lo = clamp(lo, ivec2(0), size - 1);
    vec2 f = fract(p);
    vec3 n00 = imageLoad(gfPhotonNoiseTex, ivec2(lo.x, lo.y)).rgb;
    vec3 n10 = imageLoad(gfPhotonNoiseTex, ivec2(hi.x, lo.y)).rgb;
    vec3 n01 = imageLoad(gfPhotonNoiseTex, ivec2(lo.x, hi.y)).rgb;
    vec3 n11 = imageLoad(gfPhotonNoiseTex, ivec2(hi.x, hi.y)).rgb;
    vec3 noise = mix(mix(n00, n10, f.x), mix(n01, n11, f.x), f.y);
    // Bilinear reconstruction lowers average variance; restore the original
    // shot-noise strength without adding a compensating high-frequency term.
    return noise * 1.5;
}
#endif

void gfAddPhotonNoise(inout vec3 hdr, vec2 uv) {
#if GF_PHOTON_COUNT > 0
    vec3 signal = max(hdr, vec3(0.0));
    // Remove the scene scale before deriving shot-noise variance.
    vec3 noiseBrightness = signal / sunk;
    float photonCount = float(GF_PHOTON_COUNT);
    hdr = max(signal + (sunk / GF_REFERENCE_LIGHT_SCALE) * sqrt(noiseBrightness / photonCount) * gfSamplePhotonNoise(uv), vec3(0.0));
#endif
}
#endif

void gfApplyComposite10FromTaa(vec4 taaColor) {
    finalColor = taaColor;

#ifdef GF_PHOTON_NOISE
    // Derive shot noise from pre-exposure HDR radiance after removing the
    // sunk scene scale. The later exposure multiplier scales signal and noise
    // together, preserving the requested grain response when exposure changes.
    gfAddPhotonNoise(finalColor.rgb, gl_FragCoord.xy / max(vec2(viewWidth, viewHeight), vec2(1.0)));
#endif

    // One shared exposure value for Filmic, ACES and AgX.
    float exposureValue = gfExposureScale;
    finalColor.rgb *= exposureValue;

    // Preserve the original sun/moon lens halo in the same exposed HDR space
    // as the scene.
    vec3 SunBloomColor = gfComputeSunMoonHalo() * exposureValue;
    sunBloomSeparate = vec4(SunBloomColor, 1.0);


#ifdef Vignette
    float fy=gfVignetteScale.y;
    float fx=gfVignetteScale.x;
    vec3 fp=vec3(0.0);
    float fk=0.0;
    fp.y=(texcoord.y-0.5)*fy;
    fp.x=(texcoord.x-0.5)*fx;
    fp.z=1.0;
    #if Vignette_Type==0
        fk=Vignette_classic(fp);
    #endif
    #if Vignette_Type==1
        float dl=gfVignetteStep;
        fk=Vignette_integralRect(fp,dl)/gfVignetteNormalization;
    #endif
    #if VIGNETTE_STRENGTH == 100
        finalColor.rgb*=fk;
    #elif VIGNETTE_STRENGTH > 0
        finalColor.rgb*=mix(1.0, fk, float(VIGNETTE_STRENGTH)/100.0);
    #endif
#endif

}

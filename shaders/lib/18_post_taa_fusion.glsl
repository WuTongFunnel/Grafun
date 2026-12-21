// Original composite10 logic executed after composite9 TAA in the same fragment.
// The bloom pyramid reads the exposed scene from colortex0 after this pass.
vec3 gfComputeSunMoonHalo() {
    // This pass writes the sun/moon bloom contributions, not an accumulated input.
    vec3 haloAccum = vec3(0.0);
#ifdef Sun_Bloom
    const float fall = 0.25;
    // Reconstruct the mirrored solar disc independently for each lens channel.
    // Each shape is a dimensionless weight applied to the same RGB source.
    vec2 offset = texcoord - 0.5;
    vec3 scales = vec3(GHOST_SCALE_R, GHOST_SCALE_G, GHOST_SCALE_B);
    vec3 centerRay = (gbufferProjectionInverse * vec4(0.0, 0.0, 1.0, 1.0)).xyz;
    vec3 rayDelta = (gbufferProjectionInverse * vec4(-2.0 * offset, 0.0, 0.0)).xyz;
#ifdef GF_DUAL_WATER_SHADOW
    vec3 sunDir = normalize(gfBloomSunDirection);
#else
    vec3 sunDir = normalize(sun_world);
#endif
    float radius = 2.0 * sin(radians(0.25) * 0.5);
    vec3 disc;
    for (int i = 0; i < 3; ++i) {
        vec3 ray = normalize(mat3(gbufferModelViewInverse) * (centerRay + scales[i] * rayDelta));
        float dist = length(ray - sunDir);
        float aa = max(0.5 * fwidth(dist), 1e-7);
        disc[i] = 1.0 - smoothstep(radius - aa, radius + aa, dist);
    }
    vec3 pixel_world = normalize(gfFrontPosition(ivec2(gl_FragCoord.xy)));
    vec3 ghost = disc * (length(offset) * 0.1 * float(GHOST_INTENSITY));
    float g = HALO_MIE_G;
    float mu = clamp(dot(pixel_world, sunDir), -1.0, 1.0);
    float phase = (1.0 - g*g) / (4.0 * PI * pow(1.0 + g*g - 2.0*g*mu, 1.5));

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

#if MOONLIGHT_BRIGHTNESS > 0
    // Use the same phase and intensity as direct moonlight. Skip the
    // complete lens term at zero, including its direction normalization.
    float haloG = HALO_MIE_G;
#if MOON_DISTANCE == 100
    vec3 moonDirection = -sun_world;
#else
    vec3 moonDirection = normalize(gfMoonCore);
#endif
    float moonMu = clamp(dot(pixel_world, moonDirection), -1.0, 1.0);
    float miePhase = (1.0 - haloG * haloG) /
        (4.0 * PI * pow(1.0 + haloG * haloG - 2.0 * haloG * moonMu, 1.5));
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
#endif
     #endif
    return haloAccum;
}

void gfApplyComposite10FromTaa(vec4 taaColor) {
    finalColor = taaColor;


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

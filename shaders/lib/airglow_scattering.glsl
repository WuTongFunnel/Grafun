#ifndef GRAFUN_AIRGLOW_SCATTERING_GLSL
#define GRAFUN_AIRGLOW_SCATTERING_GLSL

const vec3 gfAirglowCMF557 = vec3(0.5566, 0.9973, 0.0047);
const vec3 gfAirglowCMF630 = vec3(0.6424, 0.2650, 0.0000);
const mat3 gfAirglowXYZToRGB = mat3(
    3.2406, -0.9689,  0.0557,
   -1.5372,  1.8758, -0.2040,
   -0.4986,  0.0415,  1.0570
);
const float gfAirglowSceneUnitsPerCdM2 = sunk / 127500.0;
// 250 R (557.7 nm) and 60 R (630.0 nm) typical dark-sky zenith.
// Scale both direct and scattered contributions of each line together, so
// adding higher orders retains the same measured sea-level zenith targets.
const float gfAirglowFullScale557 = 0.889039109854;
const float gfAirglowFullScale630 = 0.972681096997;
const float gfAirglowEmission557 = gfAirglowFullScale557 * (48.35e-6 * gfAirglowSceneUnitsPerCdM2) / 0.879708068871;
const float gfAirglowEmission630 = gfAirglowFullScale630 * (2.72e-6 * gfAirglowSceneUnitsPerCdM2) / 0.247217951190;

#if defined(AIRGLOW) && defined(GF_AIRGLOW_SCATTERING) && AIRGLOW_BRIGHTNESS != 0
// Reference Earth at 6371 km. Rayleigh and Mie profiles match grafunSegmentTau,
// reference aerosol albedo 0.92; ozone is from the vertical optical-depth LUT.
// Generated offline from the spherical oxygen shells and this pack's atmosphere.
// J0 is mean direct incident radiance per unit line emission, accounting for finite
// shells, Earth occlusion, and Beer-Lambert extinction. J1..J3 are three
// subsequent transports of the isotropic Rayleigh/Mie source to each altitude.
// This incident field (J0+J1+J2+J3) supplies orders 1..4 along the view ray.
// No dynamic LUT feedback. Altitude nodes: 100 km * (i / 32)^2.
const vec3 gfAirglowIncident557[33] = vec3[33](
    vec3(9.28817491e-01, 8.30455489e-01, 6.87342604e-01),
    vec3(9.36645919e-01, 8.39064084e-01, 6.98928298e-01),
    vec3(9.50765839e-01, 8.57450082e-01, 7.25376618e-01),
    vec3(9.69622512e-01, 8.83352455e-01, 7.63041421e-01),
    vec3(9.91794261e-01, 9.14965158e-01, 8.09511003e-01),
    vec3(1.01617735e+00, 9.50850855e-01, 8.62973366e-01),
    vec3(1.04199628e+00, 9.89859330e-01, 9.21966398e-01),
    vec3(1.06863413e+00, 1.03097746e+00, 9.85220823e-01),
    vec3(1.09546015e+00, 1.07320326e+00, 1.05155845e+00),
    vec3(1.12171947e+00, 1.11547268e+00, 1.11984513e+00),
    vec3(1.14640506e+00, 1.15657495e+00, 1.18897945e+00),
    vec3(1.16875988e+00, 1.19556977e+00, 1.25794594e+00),
    vec3(1.19113407e+00, 1.23359727e+00, 1.32599580e+00),
    vec3(1.21511289e+00, 1.27145640e+00, 1.39250553e+00),
    vec3(1.24296767e+00, 1.31064780e+00, 1.45711286e+00),
    vec3(1.27811934e+00, 1.35370738e+00, 1.51979620e+00),
    vec3(1.32724875e+00, 1.40578986e+00, 1.58108294e+00),
    vec3(1.39494297e+00, 1.47098977e+00, 1.64175180e+00),
    vec3(1.47072285e+00, 1.54183873e+00, 1.70148381e+00),
    vec3(1.55101417e+00, 1.61587917e+00, 1.76066123e+00),
    vec3(1.63046439e+00, 1.68945314e+00, 1.81974498e+00),
    vec3(1.69787244e+00, 1.75466716e+00, 1.87893877e+00),
    vec3(1.76221129e+00, 1.81819813e+00, 1.94005611e+00),
    vec3(1.82932048e+00, 1.88476204e+00, 2.00502658e+00),
    vec3(1.90206421e+00, 1.95702244e+00, 2.07595965e+00),
    vec3(1.98348009e+00, 2.03796356e+00, 2.15566861e+00),
    vec3(2.07790687e+00, 2.13190032e+00, 2.24838724e+00),
    vec3(2.19267513e+00, 2.24616819e+00, 2.36144506e+00),
    vec3(2.34379204e+00, 2.39677430e+00, 2.51084352e+00),
    vec3(2.58980938e+00, 2.64227645e+00, 2.75514721e+00),
    vec3(2.88948862e+00, 2.94144053e+00, 3.05312483e+00),
    vec3(3.11087982e+00, 3.16231610e+00, 3.27282329e+00),
    vec3(3.07453928e+00, 3.12546303e+00, 3.23481316e+00)
);

const vec3 gfAirglowIncident630[33] = vec3[33](
    vec3(8.03010883e-01, 7.31964920e-01, 6.19795897e-01),
    vec3(8.09051447e-01, 7.39148793e-01, 6.29973944e-01),
    vec3(8.19885319e-01, 7.54243866e-01, 6.52979360e-01),
    vec3(8.34169524e-01, 7.75227416e-01, 6.85436257e-01),
    vec3(8.50710391e-01, 8.00473939e-01, 7.25040409e-01),
    vec3(8.68589663e-01, 8.28672293e-01, 7.69990798e-01),
    vec3(8.87157056e-01, 8.58757273e-01, 8.18774115e-01),
    vec3(9.05897074e-01, 8.89794967e-01, 8.70038411e-01),
    vec3(9.24302401e-01, 9.20893563e-01, 9.22524548e-01),
    vec3(9.41806764e-01, 9.51164372e-01, 9.75049778e-01),
    vec3(9.57712986e-01, 9.79679495e-01, 1.02652434e+00),
    vec3(9.71609513e-01, 1.00579436e+00, 1.07601410e+00),
    vec3(9.85209004e-01, 1.03037229e+00, 1.12288248e+00),
    vec3(9.99614510e-01, 1.05401742e+00, 1.16667610e+00),
    vec3(1.01635527e+00, 1.07779038e+00, 1.20720079e+00),
    vec3(1.03760470e+00, 1.10335379e+00, 1.24453869e+00),
    vec3(1.06739674e+00, 1.13386929e+00, 1.27913342e+00),
    vec3(1.10740934e+00, 1.17112002e+00, 1.31152055e+00),
    vec3(1.15006511e+00, 1.20974354e+00, 1.34151504e+00),
    vec3(1.19261576e+00, 1.24782219e+00, 1.36932963e+00),
    vec3(1.23139551e+00, 1.28281816e+00, 1.39514981e+00),
    vec3(1.26039960e+00, 1.31043454e+00, 1.41896238e+00),
    vec3(1.28549370e+00, 1.33486840e+00, 1.44154237e+00),
    vec3(1.30937567e+00, 1.35821123e+00, 1.46345822e+00),
    vec3(1.33279782e+00, 1.38111975e+00, 1.48508395e+00),
    vec3(1.35616004e+00, 1.40397337e+00, 1.50671878e+00),
    vec3(1.37975860e+00, 1.42706040e+00, 1.52861424e+00),
    vec3(1.40380398e+00, 1.45059660e+00, 1.55098615e+00),
    vec3(1.42849421e+00, 1.47478075e+00, 1.57403064e+00),
    vec3(1.45401017e+00, 1.49979703e+00, 1.59793438e+00),
    vec3(1.48069000e+00, 1.52598575e+00, 1.62303765e+00),
    vec3(1.50868940e+00, 1.55350149e+00, 1.64949122e+00),
    vec3(1.53805710e+00, 1.58239410e+00, 1.67734865e+00)
);

vec3 gfAirglowSegment(vec3 p, vec4 tau, vec3 ozoneTau, float mieAlbedo,
                      vec3 transmittance)
{
    vec3 scatter = tau.rgb + vec3(mieAlbedo * tau.a);
    if (max(scatter.x, max(scatter.y, scatter.z)) < 1e-8) return vec3(0.0);
    float altitudeKm = (length(p - earth_core_position) - MC_r) * earth_factor * 0.001;
    if (altitudeKm < 0.0 || altitudeKm > 100.0) return vec3(0.0);
    float pos = sqrt(clamp(altitudeKm / 100.0, 0.0, 1.0)) * 32.0;
    int i = min(int(pos), 31);
    float f = pos - float(i);
    vec3 J557 = mix(gfAirglowIncident557[i], gfAirglowIncident557[i + 1], f);
    vec3 J630 = mix(gfAirglowIncident630[i], gfAirglowIncident630[i + 1], f);
    vec3 J = gfAirglowEmission557 * (gfAirglowXYZToRGB * gfAirglowCMF557) * J557
           + gfAirglowEmission630 * (gfAirglowXYZToRGB * gfAirglowCMF630) * J630;

    // Approximate the incoming field as isotropic. Rayleigh and Mie phase
    // functions integrate to unity, so the local scattering source is sigma_s*J.
    // The incoming transfer is in J; apply only this segment's view extinction
    // here. The outer far-to-near recurrence handles the closer view segments.
    vec3 ext = tau.rgb + vec3(tau.a) + ozoneTau;
    vec3 stepWeight = mix((1.0 - transmittance) / max(ext, vec3(1e-8)),
                          1.0 - 0.5 * ext, lessThan(ext, vec3(1e-3)));
    return max(J, vec3(0.0)) * scatter * stepWeight * (float(AIRGLOW_BRIGHTNESS) / 100.0);
}
#endif

#endif // GRAFUN_AIRGLOW_SCATTERING_GLSL

#ifndef GRAFUN_WATER_SURFACE_GLSL
uniform int isEyeInWater;
#endif

// Linear RGB coefficients per block, shared by sun and eye paths.
#ifdef GF_BAIKAL_WATER
// PoS(ICRC2025)1176 Table 1: winter 2024, 1175 m, 450 nm.
// RGB proxies 650/550/450 nm. R/G absorption estimates, not measured.
// Scattering power law from section 3.3, midpoint exponent 1.325.
const vec3 gfWaterSigmaA = vec3(0.340, 0.067, 1.0 / 17.1);
const vec3 gfWaterSigmaS = vec3(0.0144207, 0.0179935, 0.0234742);
#else
// Combined extinction approximates iterationT 3.2.0's underwater attenuation.
const vec3 gfWaterSigmaA = vec3(0.100, 0.030, 0.012);
const vec3 gfWaterSigmaS = vec3(0.020, 0.019, 0.016);
#endif
const vec3 gfWaterSigmaT = gfWaterSigmaA + gfWaterSigmaS;

vec3 gfWaterTransmission(float waterLength)
{
    // Scaling optical distance keeps sigmaS/sigmaT finite at zero density.
    return exp(-gfWaterSigmaT * (GF_WATER_DENSITY * max(waterLength, 0.0)));
}

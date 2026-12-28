#ifndef GRAFUN_PLANT_SKY_GLSL
#define GRAFUN_PLANT_SKY_GLSL
// Empirical vegetation lighting: solar fill is 5.6% of the direct-light
// irradiance gain. Convert to radiance just as for ordinary diffuse light.
const float gfPlantScatterFactor = (0.056 / PI) * (GF_PLANT_SSS / 0.353) * GF_PLANT_TRANSMISSION;

float gfPlantDirectSun(float materialTag, vec3 lightDir, vec3 up)
{
    return materialTag == 2.0 ? clamp(0.8 * dot(lightDir, up) + 0.2, 0.0, 1.0) : 0.5;
}

float gfPlantSolarScatterWeight(float normalLightCos)
{
    return clamp(0.75 * normalLightCos + 0.25, 0.0, 1.0);
}
vec3 gfPlantFullSphereIncident(vec3 meanRadiance)
{
    return meanRadiance * (4.0 * PI);
}
#endif
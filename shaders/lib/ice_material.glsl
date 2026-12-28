#ifndef GRAFUN_ICE_MATERIAL_GLSL
#define GRAFUN_ICE_MATERIAL_GLSL
// colortex8.g: 0 = ordinary, 0.25 = ice, 1 = legacy special material.
bool gfIsIceMaterial(vec4 flags) {
    return flags.g > 0.125 && flags.g < 0.375 && flags.b < 0.5;
}
float gfIceFresnel(float cosTheta, float incidentIOR) {
    const float iceIOR = 1.31;
    float eta = incidentIOR / iceIOR;
    float ci = clamp(cosTheta, 0.0, 1.0);
    float sin2T = eta * eta * (1.0 - ci * ci);
    if (sin2T >= 1.0) return 1.0;
    float ct = sqrt(1.0 - sin2T);
    float rs = (eta * ci - ct) / (eta * ci + ct);
    float rp = (ci - eta * ct) / (ci + eta * ct);
    return 0.5 * (rs * rs + rp * rp);
}
#endif

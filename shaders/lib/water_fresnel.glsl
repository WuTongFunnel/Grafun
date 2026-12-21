float grafunWaterFresnel(float cosTheta)
{
    // Exact unpolarized Fresnel, eta = incident IOR / transmitted IOR.
    const float waterIOR = GF_WATER_IOR;
    float eta = isEyeInWater == 1 ? waterIOR : 1.0 / waterIOR;
    float ci = clamp(cosTheta, 0.0, 1.0);
    float sin2T = eta * eta * (1.0 - ci * ci);
    if (sin2T >= 1.0) return 1.0; // Total internal reflection

    float ct = sqrt(1.0 - sin2T);
    float rs = (eta * ci - ct) / (eta * ci + ct);
    float rp = (ci - eta * ct) / (ci + eta * ct);
    return 0.5 * (rs * rs + rp * rp);
}

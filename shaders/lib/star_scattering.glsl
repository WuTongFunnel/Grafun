// Sixteen stratified directions per segment: equal parts uniform sphere
// and Henyey-Greenstein. The mixture PDF weights both phase functions.
vec3 gfStarSegment(vec3 p, vec3 view, int stepIndex, vec4 tau, vec3 ozoneTau, float mieAlbedo)
{
    vec3 extinction = tau.rgb + tau.a + ozoneTau;
    if (max(extinction.x, max(extinction.y, extinction.z)) < 1e-8) return vec3(0.0);
    vec3 radial = p - earth_core_position;
    float radius = length(radial);
    if (radius < MC_r || radius > MC_ar) return vec3(0.0);
    float horizon = -sqrt(max(0.0, (radius - MC_r) * (radius + MC_r)));
    vec3 x = normalize(cross(abs(view.y) < 0.999 ? vec3(0,1,0) : vec3(1,0,0), view));
    vec3 y = cross(view, x);
    vec3 source = vec3(0.0);
    const int perDistribution = 8;
    const int directionCount = 2 * perDistribution;
    for (int j = 0; j < directionCount; ++j) {
        float index = float(stepIndex * directionCount + j) + 0.5;
        float u = (float(j % perDistribution) + fract(index * 0.754877666)) / float(perDistribution);
        float mu = 2.0 * u - 1.0;
        if (j >= perDistribution) {
            const float g = 0.76;
            float h = (1.0 - g*g) / (1.0 - g + 2.0*g*u);
            mu = clamp((1.0 + g*g - h*h) / (2.0*g), -1.0, 1.0);
        }
        float phi = 2.0 * PI * fract(index * 0.569840291);
        vec3 wi = normalize(mu * view + sqrt(max(0.0, 1.0 - mu*mu))
                            * (cos(phi) * x + sin(phi) * y));
        float projected = dot(radial, wi);
#ifndef GF_STAR_MULTISCATTERING
        if (projected < horizon) continue;
#endif
        float mie = miePhase(mu);
        float pdf = 0.5 * (0.25 / PI + mie);
        vec3 response = vec3(0.0);
        if (projected >= horizon) {
            vec3 scatter = tau.rgb * rayleighPhase(mu) + tau.a * mieAlbedo * mie;
            response = onlyafterT(p, wi) * scatter;
        }
#ifdef GF_STAR_MULTISCATTERING
        // The LUT includes incident transmission and Earth occlusion.
        // Its diffuse response already integrates the incoming phase function.
        response += gfMultiScatterResponse(projected / radius, radius)
                  * (tau.rgb + tau.a * mieAlbedo);
#endif
        source += gfStarRadiance(wi) * response / pdf;
    }
    // Integrate extinction inside this segment. The outer far-to-near
    // recurrence attenuates the result through every nearer segment.
    vec3 weight = (1.0 - exp(-extinction)) / max(extinction, vec3(1e-8));
    weight = mix(weight, 1.0 - 0.5 * extinction, lessThan(extinction, vec3(1e-3)));
    return source * (weight / float(directionCount));
}

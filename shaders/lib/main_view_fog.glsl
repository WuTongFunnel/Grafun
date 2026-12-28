#ifdef GF_HALF_RES_FOG

uniform sampler2D gfFogTransportTex;
uniform sampler2D gfFogScatterTex;

bool gfReadHalfResolutionFog(ivec2 pixel, bool sky, vec3 endpoint,
                             out vec3 transmittance, out vec3 inScatteredLight)
{
    transmittance = vec3(1.0);
    inScatteredLight = vec3(0.0);
#if GF_WATER_RENDER_TYPE == 0
    if (isEyeInWater == 1) return false;
#endif
    ivec2 fogSize = textureSize(gfFogTransportTex, 0);
    if (any(lessThanEqual(fogSize, ivec2(0)))) return false;

    ivec2 sceneSize = textureSize(depthtex0, 0);
    vec2 fogCoord = (vec2(pixel) + 0.5) * (vec2(fogSize) / vec2(sceneSize)) - 0.5;
    ivec2 base = ivec2(floor(fogCoord));
    vec2 fraction = fract(fogCoord);
    float endpointDistance = length(endpoint);
    float depthTolerance = max(0.5, endpointDistance * 0.02);
    // Packed alpha is log2(1+distance), negative for sky and zero for holes.
    // Only filter in hardware if all four taps agree with the full-res pixel.
    // Clamp the footprint to texel centers, including odd viewport sizes.
    vec2 halfTexel = 0.5 / vec2(fogSize);
    vec2 uv = clamp((vec2(pixel)+0.5)/vec2(sceneSize), halfTexel, 1.0-halfTexel);
    vec4 tags = textureGather(gfFogTransportTex, uv, 3);
    bool smoothArea = all(lessThan(tags, vec4(0.0)));
    if (!sky) {
        float center = log2(1.0 + endpointDistance);
        float tolerance = 0.18 * depthTolerance / (1.0 + endpointDistance);
        smoothArea = all(greaterThan(tags, vec4(0.0))) &&
                     all(lessThanEqual(abs(tags-center), vec4(tolerance)));
    }
    if (smoothArea) {
        transmittance = textureLod(gfFogTransportTex, uv, 0.0).rgb;
        inScatteredLight = textureLod(gfFogScatterTex, uv, 0.0).rgb;
        return true;
    }
    float totalWeight = 0.0;
    vec3 transportSum = vec3(0.0);
    vec3 scatterSum = vec3(0.0);

    for (int y = 0; y < 2; ++y) {
        float weightY = y == 0 ? 1.0 - fraction.y : fraction.y;
        for (int x = 0; x < 2; ++x) {
            float weight = (x == 0 ? 1.0 - fraction.x : fraction.x) * weightY;
            // The bilateral depth factor can only decrease this weight.
            if (weight <= 1e-6) continue;
            ivec2 offset = ivec2(x, y);
            ivec2 samplePixel = clamp(base + offset, ivec2(0), fogSize - 1);
            vec4 packedTransport = texelFetch(gfFogTransportTex, samplePixel, 0);
            if (abs(packedTransport.a) < 1e-5) continue;

            bool sampleSky = packedTransport.a < 0.0;
            if (sampleSky != sky) continue;

            if (!sky) {
                float sampleDistance = exp2(packedTransport.a) - 1.0;
                weight *= exp(-abs(sampleDistance - endpointDistance) / depthTolerance);
            }
            if (weight <= 1e-6) continue;

            transportSum += packedTransport.rgb * weight;
            scatterSum += texelFetch(gfFogScatterTex, samplePixel, 0).rgb * weight;
            totalWeight += weight;
        }
    }

    if (totalWeight <= 1e-5) return false;
    transmittance = transportSum / totalWeight;
    inScatteredLight = scatterSum / totalWeight;
    return true;
}
#endif

void gfMainSkyTransport(ivec2 pixel, vec3 dir, out vec3 T, out vec3 S)
{
#if defined(GF_GROUND_FOG_LUT) && defined(GF_READ_GROUND_FOG_VIEW)
    vec4 fog = gfReadGroundFogSkyView(dir);
    T = vec3(fog.a);
    S = fog.rgb;
#else
#ifdef GF_HALF_RES_FOG
    if (gfReadHalfResolutionFog(pixel, true, dir, T, S)) return;
#endif
    gfSkyFogTransport(vec3(0.0), dir, T, S);
#endif
}

vec3 gfMainSurfaceFog(vec3 sceneColor, ivec2 pixel, vec3 endpoint, float light)
{
#ifdef GF_HALF_RES_FOG
    vec3 T, S;
    if (gfReadHalfResolutionFog(pixel, false, endpoint, T, S))
        return sceneColor * T + S;
#endif
    return groundFog(sceneColor, vec3(0.0), endpoint, light);
}
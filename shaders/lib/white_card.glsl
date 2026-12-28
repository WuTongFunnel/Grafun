#include "/lib/water_sunlight.glsl"

uniform ivec2 eyeBrightnessSmooth;

// One virtual diffuse receiver per frame. Camera-space +Z faces the lens.
vec3 gfWhiteCardTarget(vec3 skyIrradiance)
{
    vec3 n = normalize(gbufferModelViewInverse[2].xyz);
    const float distanceToLens = 0.5;
    vec3 p = -distanceToLens * n;
    vec3 up = gfLocalUp(p);
    vec2 light = clamp(vec2(eyeBrightnessSmooth) / 240.0, 0.0, 1.0);
    light *= light;
    vec3 irradiance = blocklightColor * (smoothstep(0.0, 1.0, light.x) * light.x)
                    + gfHandLight / dot(p, p);

    irradiance += skyIrradiance * light.y;

#ifdef Realtime_Sunlight
    vec3 sun = light_color * onlyafterT(gfAirSamplePosition(p), sun_world);
    vec3 moon = moon_color * onlyafterT(gfAirSamplePosition(p), -sun_world);
#else
    vec3 sun = texelFetch(colortex14, ivec2(3, 1), 0).rgb;
    vec3 moon = texelFetch(colortex14, ivec2(3, 2), 0).rgb;
#endif
    bool day = gfWaterActiveLightIsSun();
    vec3 L = gfWaterActiveLightDirection();
    vec4 clip = shadowProjection * (shadowModelView * vec4(p, 1.0));
    // No card geometry exists in the map. Only nearer blockers count.
    GfShadowReceiver receiver = gfPointReceiver();
    receiver.normal = n;
    vec4 cardClip = clip;
    vec3 transmission = gfWaterSunlight(clip, p, up, receiver, -distanceToLens, L
#ifdef DISTANT_HORIZONS
        , false
#endif
    );
    // Preserve a refracted ray's water entry. For an air ray, advance
    // along light-space +Z without changing the shadow texel footprint.
    if (all(equal(clip, cardClip))) {
        float skip = gfHeadExitDistance(vec3(0.0, 0.0, -distanceToLens));
        clip += shadowProjection[2] * skip;
#if GF_SHADOW_BIAS_TYPE == 2
        receiver.normal = mat3(shadowModelView) * n;
#endif
    }
    if (day && (sun_theta_c < 0.0 || dot(up, sun_world) < 0.0))
        sun *= sunCanReachPoint(gfAirSamplePosition(p), sun_world);
    vec3 direct = (day ? sun : moon) * max(dot(n, L), 0.0) * transmission;
    if (day) direct += moon * max(dot(n, -sun_world), 0.0);
    if (any(notEqual(direct, vec3(0.0))))
        irradiance += gfReceiverShadow(clip, receiver) * direct;

    // The Lambertian 1/pi cancels during normalization.
    float Y = dot(irradiance, vec3(0.2126, 0.7152, 0.0722));
    return Y > 1e-6 && !isinf(Y) ? irradiance / Y : vec3(0.0);
}

#ifndef GRAFUN_WATER_SHELL_GLSL
#define GRAFUN_WATER_SHELL_GLSL
// A geometry miss has no reliable seabed color. Use a bounded virtual
// ocean shell, retaining the existing deep-ocean maximum optical path.
const float gfShellMaxWaterDistance = 11000.0;

// All heights here refer to the actual bent geometry, not the atmosphere
// camera radius (which is clamped above sea level for underwater cameras).
float gfShellWaterLength(vec3 startPos, vec3 dir, float surfaceHeight, out bool exitsSea)
{
    exitsSea = false;
    float radius = gfGeometryRadius + surfaceHeight;
    float heightDelta = gfRadialHeight(startPos) - surfaceHeight;
    if (heightDelta > 0.015 || radius <= 1e-3) return 0.0;
    heightDelta = min(heightDelta, 0.0);
    vec3 relative = vec3(startPos.x, gfGeometryRadius + startPos.y, startPos.z);
    float b = dot(relative, dir);
    // Factor r^2-R^2 to retain sub-block depth at an Earth-sized radius.
    float c = heightDelta * (2.0 * radius + heightDelta);
    float root = sqrt(max(b * b - c, 0.0));
    // Rationalized outward root avoids catastrophic cancellation.
    float outer = b > 0.0 ? -c / max(b + root, 1e-8) : root - b;
    float travel = max(outer, 0.0);
    exitsSea = true;

    // No fake seabed color: the inner shell only terminates the fog volume.
    float thickness = min(gfShellMaxWaterDistance, radius * 0.5);
    float innerRadius = radius - thickness;
    float innerDelta = heightDelta + thickness;
    float ci = innerDelta * (2.0 * innerRadius + innerDelta);
    float disc = b * b - ci;
    if (innerDelta < 0.0) {
        // Already below the virtual shell: retain a finite dark-water fog path.
        exitsSea = false;
        return gfShellMaxWaterDistance;
    }
    if (b < 0.0 && disc > 0.0 && ci > 0.0) {
        float innerHit = ci / max(-b + sqrt(disc), 1e-8);
        if (innerHit < travel) {
            travel = innerHit;
            exitsSea = false;
        }
    }
    if (travel > gfShellMaxWaterDistance) {
        travel = gfShellMaxWaterDistance;
        exitsSea = false;
    }
    return travel;
}

// Geometry-free water transport. No SSR/Hi-Z, screen-depth, or shadow-map
// lookup during the march. Sky radiance is cached; depth is radial.
vec3 gfMarchShellFog(vec3 background, vec3 startPos, vec3 dir, float travel, float surfaceHeight)
{
    if (travel <= 1e-5 || GF_WATER_DENSITY == 0.0) return background;
    vec3 ambient = texelFetch(colortex14, GF_GENERIC_SKY_CACHE_POS, 0).rgb;
#ifdef Realtime_Sunlight
    vec3 solar = light_color * onlyafterT(gfAirSamplePosition(startPos), sun_world);
#else
    vec3 solar = texelFetch(colortex14, ivec2(3, 1), 0).rgb;
#endif
    vec3 weight = gfWaterSigmaS / gfWaterSigmaT;
    float rate = max(0.0275 * GF_WATER_DENSITY, 1e-4);
    float span = 1.0 - exp(-rate * travel);
    vec3 T = vec3(1.0), fog = vec3(0.0);
    for (int i = 0; i < gfWaterViewSteps; ++i) {
        float u = (float(i) + 0.5) / float(gfWaterViewSteps);
        float uEnd = float(i + 1) / float(gfWaterViewSteps);
        float t = -log(max(1.0 - span * u, 1e-7)) / rate;
        float edge = i + 1 == gfWaterViewSteps ? travel :
                     -log(max(1.0 - span * uEnd, 1e-7)) / rate;
        vec3 samplePos = startPos + min(t, travel) * dir;
        float depth = max(surfaceHeight - gfRadialHeight(samplePos), 0.0);
        vec3 incoming = ambient * gfWaterTransmission(depth);
        vec3 up = gfLocalUp(samplePos);
        float mu = dot(up, sun_world);
        if (mu > 0.0) {
            float ct = gfWaterLightCosT(mu);
            vec3 toSun = gfAirWaterEta * (sun_world - up * mu) + up * ct;
            float phase = gfWaterSunPhase(dot(dir, toSun)) / (4.0 * PI);
            incoming += solar * gfWaterInterfaceT(mu) * phase
                        * gfWaterTransmission(depth / max(ct, 1e-6));
        }
        vec3 nextT = gfWaterTransmission(edge);
        fog += (T - nextT) * incoming;
        T = nextT;
    }
    return background * gfWaterTransmission(travel) + weight * fog;
}

vec3 gfShellWaterOnly(vec3 surface, vec3 ray)
{
    vec3 dir = dot(ray, ray) > 1e-8 ? normalize(ray) : -gfLocalUp(surface);
    float surfaceHeight = gfRadialHeight(surface);
    bool exitsSea;
    float travel = gfShellWaterLength(surface, dir, surfaceHeight, exitsSea);
    return gfMarchShellFog(vec3(0.0), surface, dir, travel, surfaceHeight);
}

// The caller supplies the actual interface normal facing the incident
// medium. A valid exiting ray may point below the world's horizon, e.g.
// through a vertical sheet of water. Only its local hemisphere matters.
#ifndef GF_SHELL_UNDERWATER_ONLY
vec3 gfShellExitSky(vec3 surface, vec3 dir, vec3 interfaceNormal, bool showSun, out bool visibleSun)
{
    visibleSun = false;
    if (dot(dir, interfaceNormal) > 1e-6)
        return gfShellWaterOnly(surface, dir);
    visibleSun = showSun;
    vec3 background = gfSkyBackgroundDisc(dir, vec2(0.0), 1.0, 0.0, showSun).rgb;
    vec4 planet = renderEarth(surface, dir);
    if (planet.a > 0.5 && !showSun) background = planet.rgb;
    return gfSkyAirSegment(surface, surface + dir, background, 1.0, 64);
}
#endif

// Camera below water, neither native nor DH front depth has geometry.
vec3 gfShellUnderwaterMiss(vec3 dir)
{
    vec3 startPos = vec3(0.0);
    float surfaceHeight = MC_sealevel - cameraPosition.y;
    // Inland water above the global sea may lack any visible surface marker.
    if (surfaceHeight <= 0.0) surfaceHeight = 0.5;
    bool exitsSea;
    float travel = gfShellWaterLength(startPos, dir, surfaceHeight, exitsSea);
    vec3 background = vec3(0.0);
    if (exitsSea) {
        vec3 exitPos = dir * travel;
        // The distant virtual interface is a reflection-only water boundary.
        // Real nearby water keeps its original refraction / Fresnel handling.
        vec3 up = gfLocalUp(exitPos);
        vec3 reflected = normalize(reflect(dir, up));
        bool unused;
        float secondTravel = gfShellWaterLength(exitPos, reflected, surfaceHeight, unused);
        // No sky, terrain color, or screen-space sample behind this boundary.
        background = gfMarchShellFog(vec3(0.0), exitPos, reflected, secondTravel, surfaceHeight);
        // The observer-to-interface segment must use the same medium and
        // shadow transport as a real visible water interface. Only the
        // geometry-free reflected leg uses the shell integrator.
        return gfWaterFog(background, startPos, exitPos, true);
    }
    return gfMarchShellFog(background, startPos, dir, travel, surfaceHeight);
}
#endif

#version 450 compatibility
#include "/lib/scene_composite.glsl"
/* RENDERTARGETS: 0,9 */
layout(location=0) out vec4 finalcolor;
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/13_water_surface.glsl"
#endif
#include "/lib/main_view_fog.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_fog.glsl"
#include "/lib/water_shell.glsl"
#endif
#ifdef SKY_VIEW_LUT
// Space-only primary sky: use the direct full-precision camera ray, never
// the half-float G-buffer position reserved for real geometry.
// Only the narrow solid limb requires double precision. Construct the
// ray from the integer/half-integer pixel coordinate BEFORE arithmetic
// or normalization rounds it to a single-precision direction.
dvec3 gfPreciseSpaceRay(dvec2 pixelCoord)
{
    dvec2 size = dvec2(double(viewWidth), double(viewHeight));
    dvec4 clip = dvec4(2.0 * pixelCoord / size - 1.0, 1.0, 1.0);
    dvec4 view = dmat4(gbufferProjectionInverse) * clip;
    dvec3 ray = normalize(dmat3(mat3(gbufferModelViewInverse)) * view.xyz);
    return view.w < 0.0 ? -ray : ray;
}

double gfPrecisePlanetImpact2(dvec3 ray)
{
    dvec3 offset = -dvec3(earth_core_position) / double(MC_r);
    dvec3 transverse = cross(offset, ray);
    return dot(transverse, transverse);
}

bool gfPrecisePlanetHit(dvec3 ray, out vec3 surface)
{
    dvec3 offset = -dvec3(earth_core_position) / double(MC_r);
    dvec3 transverse = cross(offset, ray);
    double impact2 = dot(transverse, transverse);
    double along = -dot(offset, ray);
    surface = vec3(0.0);
    if (impact2 > 1.0 || along <= 0.0) return false;
    double t = (along - sqrt(max(1.0 - impact2, 0.0))) * double(MC_r);
    if (t < 0.0) return false;
    surface = vec3(ray * t);
    return true;
}

vec3 gfSpaceViewRadiance(vec3 direction, vec3 stellarDirection, vec3 baseColor,
                         int groundClass, vec3 preciseSurface)
{
    float groundT = groundClass < 0 ? gfEarthSurfaceDistance(vec3(0.0), direction)
                    : groundClass == 1 ? length(preciseSurface) : -1.0;
    vec3 background;
    vec3 T = onlyafterT(vec3(0.0), direction);
    if (groundT >= 0.0) {
        vec3 surface = groundClass == 1 ? preciseSurface : direction * groundT;
        background = earth(surface, direction);
        vec3 surfaceT = onlyafterT(gfAirSamplePosition(surface), direction);
        T = clamp(T / max(surfaceT, vec3(1e-12)), vec3(0.0), vec3(1.0));
    } else {
        background = baseColor + skybackground(stellarDirection, vec2(0.0), 1.0, 0.0).rgb;
    }
    return gfSampleSkyViewScatteringClass(direction, groundT >= 0.0 ? 1 : 0, vec3(1.0)) + background * T;
}
#endif

void gfSceneColorMain()
{
    ivec2 pixel = ivec2(gl_FragCoord.xy);
#ifdef SKY_VIEW_LUT
    // This condition is frame-uniform, so derivatives are defined even
    // when an adjacent foreground pixel later takes another branch.
    vec3 spaceRay = vec3(0.0);
    float spaceImpact = 0.0;
    float spaceFootprint = 0.0;
    if (gfCameraRadius >= MC_ar) {
        spaceRay = normalize(screenxyz_to_worldxyz(vec4(texcoord, 1.0, 1.0)));
        spaceImpact = length(cross(spaceRay, -earth_core_position / MC_r));
        spaceFootprint = max(fwidth(spaceImpact), 1e-6);
    }
#endif
    // DH can replace native sky with terrain, but cannot turn terrain into sky.
    if (texelFetch(depthtex0, pixel, 0).r < 1.0) discard;
    // colortex0 contains the opaque lighting result. Reuse per-pixel results locally.
    vec4 materialFlags = texelFetch(colortex8, pixel, 0);
    GfSceneLayers layers = gfSceneLayers(pixel, texcoord);
    bool frontSky = layers.front >= 1.0;
    bool backSky = layers.rear >= 1.0;
    bool hasTransparentLayer = layers.translucent;
    if (!frontSky) discard;
    vec3 translucentAlphaColor;
    vec3 sceneColor = gfComposeTranslucentBeforeFog(
        materialFlags, gfSceneHdrFetch(colortex0, pixel, 0), pixel, backSky, translucentAlphaColor);
    float camera_r = gfCameraRadius;
    // The front MRT stores zero alpha on every non-translucent pixel.
    vec3 pixel_world_pos0 = hasTransparentLayer ? gfFrontPosition(pixel)
                                               : texelFetch(colortex15, pixel, 0).xyz;

#if GF_WATER_RENDER_TYPE == 0
    // Both native and DH front depths are sky: use the virtual water shell.
    if (isEyeInWater == 1) {
        vec3 direction = normalize(screenxyz_to_worldxyz(vec4(texcoord, 1.0, 1.0)));
        finalcolor = vec4(gfShellUnderwaterMiss(direction), 1.0);
        return;
    }
#endif
#ifdef SKY_VIEW_LUT
    // A geometric silhouette is a visibility discontinuity, not a blurred
    // texture. Supersample only the narrow pixel footprint at either tangent.
    if (gfCameraRadius >= MC_ar) {
#ifdef DEBUG_SPACE_LIMB_MASK
        // Middle third: exact primary-ray geometry mask before postprocessing.
        if (texcoord.x >= 1.0/3.0 && texcoord.x < 2.0/3.0) {
            vec3 debugSurface;
            bool debugHit = gfPrecisePlanetHit(gfPreciseSpaceRay(dvec2(gl_FragCoord.xy)), debugSurface);
            finalcolor = vec4(debugHit ? vec3(0.35,0.65,0.35) : vec3(0.015), 1.0);
            return;
        }
#endif
        float outerImpact = MC_ar / MC_r;
        bool precisePlanet = dot(spaceRay, earth_core_position) > 0.0
                          && abs(spaceImpact - 1.0) <= max(spaceFootprint * 4.0, 8e-6);
        bool limb = abs(spaceImpact - outerImpact) <= spaceFootprint * 0.8;
        dvec2 precisePixel = dvec2(gl_FragCoord.xy);
        if (precisePlanet) {
            double center = gfPrecisePlanetImpact2(gfPreciseSpaceRay(precisePixel));
            double dx = abs(gfPrecisePlanetImpact2(gfPreciseSpaceRay(precisePixel + dvec2(1.0,0.0))) - center);
            double dy = abs(gfPrecisePlanetImpact2(gfPreciseSpaceRay(precisePixel + dvec2(0.0,1.0))) - center);
            limb = limb || abs(center - 1.0) <= max(dx+dy, 1e-14) * 0.8;
        }
        vec3 fogT, fogS;
        gfMainSkyTransport(pixel, spaceRay, fogT, fogS);
        int samples = limb ? 4 : 1;
        vec3 spaceColor = vec3(0.0);
        vec2 pixelSize = 1.0 / vec2(viewWidth, viewHeight);
        for (int i = 0; i < samples; ++i) {
            vec3 ray = spaceRay;
            vec3 starRay = ray;
            vec3 preciseSurface = vec3(0.0);
            int groundClass = -1;
            vec2 offset = limb ? vec2((i & 1) == 0 ? -0.25 : 0.25,
                                      i < 2 ? -0.25 : 0.25) : vec2(0.0);
            if (precisePlanet) {
                dvec3 exactRay = gfPreciseSpaceRay(precisePixel + dvec2(offset));
                groundClass = gfPrecisePlanetHit(exactRay, preciseSurface) ? 1 : 0;
                ray = normalize(vec3(exactRay));
                starRay = ray;
            } else if (limb) {
                ray = normalize(screenxyz_to_worldxyz(
                    vec4(texcoord + offset * pixelSize, 1.0, 1.0)));
                starRay = ray;
            }
#ifdef TAA
            else {
                starRay = normalize(screenxyz_to_worldxyz(
                    vec4(texcoord + 0.5 * djlitter, 1.0, 1.0)));
            }
#endif
            spaceColor += gfSpaceViewRadiance(ray, starRay, sceneColor, groundClass, preciseSurface);
        }
        spaceColor /= float(samples);
        spaceColor = gfCloudSky(vec3(0.0), spaceRay, spaceColor, false) * fogT;
        spaceColor += fogS;
        finalcolor = vec4(spaceColor, 1.0);
        return;
    }
#endif

const int ATMOSPHERE_STEPS = 64;

// The sky is generated ONLY here (not inside atmosphere()).
// Independently rendered Earth overwrites background stars on a hit.
{
#ifdef TAA
    // Sample all visible celestial elements (sun disc, moon and star map)
    // with one subpixel-jittered view ray. TAA accumulates those samples;
    // the smooth atmospheric scattering and transmittance keep their normal
    // pixel-center direction below.
    vec3 starDirection = screenxyz_to_worldxyz(
        vec4(texcoord + 0.5 * djlitter, 1.0, 1.0));
    sceneColor += skybackground(starDirection, texcoord, 1.0, 0.0).rgb;
#else
    sceneColor += sky(texcoord, 1.0, camera_r).rgb;
#endif

    vec4 planet = renderEarth(vec3(0.0), pixel_world_pos0);
    if (planet.a > 0.5)
        sceneColor = planet.rgb;
}

vec3 skyDirection = normalize(pixel_world_pos0);
vec3 fogT, fogS;
gfMainSkyTransport(pixel, skyDirection, fogT, fogS);
vec3 result = sceneColor;
#ifdef SKY_VIEW_LUT
        vec3 rayDirection = normalize(pixel_world_pos0);
        vec3 skyViewScattering = gfSampleSkyViewScatteringClass(rayDirection, -1, vec3(1.0));

        // If the view hits the solid Earth, attenuate only the camera-to-ground
        // segment; never sample atmospheric transmittance through the planet.
        vec3 backgroundT = onlyafterT(vec3(0.0), rayDirection);
        vec2 groundHit = intersectGround(vec3(0.0), rayDirection);
        if (groundHit.x >= 0.0 && groundHit.y >= 0.0)
        {
            vec3 nearPoint = rayDirection * groundHit.x;
            // Keep the LUT lookup just above the surface to avoid float rounding
            // placing the exact sphere intersection below MC_r.
            // Reverse-ray transmittances isolate the finite camera-ground path.
            vec3 surfaceT = onlyafterT(nearPoint, rayDirection);
            backgroundT = clamp(backgroundT / surfaceT,
                                vec3(0.0), vec3(1.0));
        }

        result = skyViewScattering + sceneColor * backgroundT;
#else
        // Without SkyViewLUT, sky pixels still use the original atmosphere.
        vec3 lowAir;
        result = atmosphere(
            vec3(0.0),
            pixel_world_pos0,
            sceneColor,
            1.0,
            ATMOSPHERE_STEPS, false, lowAir
        );
#ifdef AIRGLOW
        result += airglow(vec3(0.0), normalize(pixel_world_pos0));
#endif
#endif
finalcolor = vec4(result, 1.0);

    {
        finalcolor.rgb = gfCloudSky(vec3(0.0), skyDirection, finalcolor.rgb, false) * fogT;
        finalcolor.rgb += fogS;
    }
}

// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    finalcolor.rgb = gfSceneHdrEncode(finalcolor.rgb);
    gfSceneAlphaOut = vec4(finalcolor.a, 0.0, 0.0, finalcolor.a);
}

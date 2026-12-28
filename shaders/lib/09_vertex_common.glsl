#ifndef GRAFUN_VERTEX_COMMON_GLSL
#define GRAFUN_VERTEX_COMMON_GLSL

// Shared values are computed by calculateVertexCommon() in the vertex stage.
// Fragment shaders receive the same values through flat inputs; they do not
// recompute these expressions. This is per vertex / per pass, not once per frame.
#include "/lib/00_globals.glsl"

uniform vec3 sunPosition;
uniform int worldTime;
uniform float sunAngle;
uniform vec3 sun_origin_base_color;

// Configuration constants: these never require a varying or a texture cache.
// Planet curvature is kept for the moon and the independent volumetric clouds.
const float earth_factor = float(EARTH_RADIUS_SCALE);
#ifdef GF_VOXEL_RT
const float ambientOcclusionLevel = 0.0;
#else
const float ambientOcclusionLevel = 1.0;
#endif
const float earth_r = 6371000.0;
const float atom_height = 100000.0;
const float MC_r = earth_r / earth_factor;
const float MC_atom_height = atom_height / earth_factor;
const float MC_ar = MC_r + MC_atom_height;
const float MC_sealevel = float(SEA_LEVEL_Y);
// The atmosphere sees the observer on the surface even in low terrain.
vec3 gfAtmosphereCameraPosition()
{
    return vec3(cameraPosition.x, max(cameraPosition.y, MC_sealevel), cameraPosition.z);
}
#include "/lib/14_earth_rotation.glsl"
const float sunk = GF_SCENE_LIGHT_SCALE;
#if BLOCKLIGHT_STRENGTH == 100
const vec3 blocklightColor = sunk * (3.0 / 2600.0) * vec3(BLOCKLIGHT_COLOR_R, BLOCKLIGHT_COLOR_G, BLOCKLIGHT_COLOR_B);
#else
const vec3 blocklightColor = sunk * (3.0 / 2600.0) * vec3(BLOCKLIGHT_COLOR_R, BLOCKLIGHT_COLOR_G, BLOCKLIGHT_COLOR_B) * (float(BLOCKLIGHT_STRENGTH) / 100.0);
#endif

#ifdef GF_SKY_COMPUTE
    #define GRAFUN_COMMON_IO
#elif defined(GRAFUN_VERTEX_STAGE)
    #define GRAFUN_COMMON_IO flat out
#else
    #define GRAFUN_COMMON_IO flat in
#endif

GRAFUN_COMMON_IO vec3 sun_view;
GRAFUN_COMMON_IO vec3 sun_world;
GRAFUN_COMMON_IO vec3 light_color;
GRAFUN_COMMON_IO vec3 sun_see_color;
// Approximate whole-sky catalog-integrated starlight (Gaia DR3 + Hipparcos, Johnson V).
// Photopic catalog reference only: not total sky brightness, local airglow or DGL.
const float gfMilkyWayCatalogMeanCdM2 = 101e-6;
const float gfMilkyWayReferenceSunLux = 127500.0;
// Solid-angle-weighted Rec.709 Y after decoded linear sampling and the render-time Galactic-latitude gain.
const float gfMilkyWayVisualMeanY = 0.004620242857;
const float gfMilkyWayLightMeanY = 0.004624153274;
float gfMilkyWayRadianceScale(float mapMeanY)
{
    return (sunk / gfMilkyWayReferenceSunLux) * (gfMilkyWayCatalogMeanCdM2 / mapMeanY);
}
GRAFUN_COMMON_IO vec3 moon_color;
GRAFUN_COMMON_IO float moon_phase;
GRAFUN_COMMON_IO float moonk;
GRAFUN_COMMON_IO float sun_theta_c;
GRAFUN_COMMON_IO float sun_theta_s;
GRAFUN_COMMON_IO vec3 earth_core_position;
GRAFUN_COMMON_IO float gfCameraRadius;
GRAFUN_COMMON_IO float gfGeometryRadius;
GRAFUN_COMMON_IO vec3 gfEarthCenterWorld;
GRAFUN_COMMON_IO vec3 gfHandLight;
GRAFUN_COMMON_IO vec2 gfPixelSize;

GRAFUN_COMMON_IO vec3 gfMoonCore;
GRAFUN_COMMON_IO float gfMoonIntersectionC;
GRAFUN_COMMON_IO float gfMoonInside;
GRAFUN_COMMON_IO vec3 gfMoonSunWorld;
GRAFUN_COMMON_IO vec3 gfMoonBasisX;
GRAFUN_COMMON_IO vec3 gfMoonBasisY;
GRAFUN_COMMON_IO vec3 gfMoonBasisZ;
GRAFUN_COMMON_IO vec4 gfEarthPose;
#ifdef GF_EARTH_ADVANCE
flat out vec4 gfEarthPoseLow;
flat out vec4 gfEarthCameraXZ;
#endif
GRAFUN_COMMON_IO mat3 gfStarRotation;

#if defined(GRAFUN_COMPOSITE8) && defined(Sun_Bloom)
    GRAFUN_COMMON_IO vec3 center_world;
    GRAFUN_COMMON_IO vec3 gfCameraShadow;
    GRAFUN_COMMON_IO float gfSunVisibilityAtCamera;
    GRAFUN_COMMON_IO vec2 gfSunUv;
    GRAFUN_COMMON_IO vec2 gfMoonUv;
#endif

#ifdef GRAFUN_COMPOSITE9
    GRAFUN_COMMON_IO float gfExposureDivisor;
    #ifdef Vignette
        GRAFUN_COMMON_IO vec2 gfVignetteScale;
        #if Vignette_Type == 1
            GRAFUN_COMMON_IO float gfVignetteStep;
            GRAFUN_COMMON_IO float gfVignetteNormalization;
        #endif
    #endif
#endif


#undef GRAFUN_COMMON_IO

#if defined(GRAFUN_VERTEX_STAGE) || defined(GF_SKY_COMPUTE)

// Existing helpers are defined by function.glsl after this include.
// Keep the original rotation implementation, including its coefficients.
vec3 rotateVectorAroundAxis(vec3 v, vec3 axis, float angle);
vec3 rotateVectorAroundAxisSC(vec3 v, vec3 axis, float s, float c);


#if defined(GRAFUN_COMPOSITE8) && defined(Sun_Bloom)
    vec3 gfHeadShadow();
    vec3 screenxyz_to_worldxyz(vec4 p);
    float sunCanReachPoint(vec3 P, vec3 sunDir);
#endif

#if defined(GRAFUN_COMPOSITE9) && defined(Vignette) && Vignette_Type == 1
    float Vignette_integralRect(vec3 fp, float a);
#endif

vec3 calculateVertexStarColumn(vec3 column, vec3 sunAxis, float sinAngle, float cosAngle)
{
    column = rotateVectorAroundAxisSC(column, sunAxis, sinAngle, cosAngle);
    column = rotateVectorAroundAxis(column, sunAxis, radians(-90.0));
    return rotateVectorAroundAxis(column, vec3(1.0, 0.0, 0.0), radians(60.0));
}

void calculateVertexCommon()
{
    // Sun, moon and camera values: none depend on gl_Vertex or texcoord.
    // Synodic cycle, full moon at midnight on day zero.
    moon_phase =2.0 * PI * fract((mod(float(worldDay), 29.53059)
        + float(worldTime) / 24000.0 - 0.75) / 29.53059);
    sun_view = normalize(sunPosition);
    sun_world = mat3(gbufferModelViewInverse) * sun_view;
    light_color = sunk * sun_origin_base_color;
#if SUN_BRIGHTNESS != 100
    light_color *= float(SUN_BRIGHTNESS) / 100.0;
#endif
#if SUN_COLOR_R != 100 || SUN_COLOR_G != 100 || SUN_COLOR_B != 100
    light_color *= vec3(SUN_COLOR_R, SUN_COLOR_G, SUN_COLOR_B) / 100.0;
#endif
    // The visible sun disc belongs to the sky/stars rendering chain.
    // Local ground-fog lighting attenuation is handled by the fog integration,
    // not by modifying this shared sunlight source.
#if SUN_SIZE == 100
    sun_see_color = light_color / (2.0 * PI * (1.0 - cos(radians(0.25))));
#else
    sun_see_color = light_color / (2.0 * PI * (1.0 - cos(radians(0.25 * float(SUN_SIZE) / 100.0))));
#endif
    // Full-moon visible irradiance relative to the reference sun at TOA.
    // Approximate phase darkening with a normalized Lambert sphere.
    float alpha = acos(clamp(cos(moon_phase), -1.0, 1.0));
    moonk = 2.45e-6 * max(0.0, (sin(alpha) + (PI-alpha)*cos(alpha)) / PI);
    moon_color = sunk * moonk * sun_origin_base_color;
#if MOONLIGHT_BRIGHTNESS != 100
    moon_color *= float(MOONLIGHT_BRIGHTNESS) / 100.0;
#endif
    sun_theta_c = dot(sun_world, vec3(0.0, 1.0, 0.0));
    sun_theta_s = sqrt(max(0.0, 1.0 - sun_theta_c * sun_theta_c));
    // Clamp the atmosphere only. Terrain, water depth and reprojection use the real camera.
    float skyAltitude = gfAtmosphereCameraPosition().y - MC_sealevel;
    gfCameraRadius = MC_r + skyAltitude;
    earth_core_position = vec3(0.0, -gfCameraRadius, 0.0);
    gfGeometryRadius = cameraPosition.y - MC_sealevel + MC_r;
    gfEarthCenterWorld = vec3(cameraPosition.x, MC_sealevel - MC_r, cameraPosition.z);
    gfHandLight = 0.2*heldBlockLightValue * blocklightColor;
    gfPixelSize = vec2(1.0 / viewWidth, 1.0 / viewHeight);

    vec3 sunAxis = rotateVectorAroundAxis(vec3(0.0, 0.0, 1.0),
        vec3(1.0, 0.0, 0.0), radians(-rotation));
    float moon_distance = MC_r * 59.0;
#if MOON_DISTANCE != 100
    moon_distance *= float(MOON_DISTANCE) / 100.0;
#endif
    float moon_r = 0.2727 * MC_r;
#if MOON_SIZE != 100
    moon_r *= float(MOON_SIZE) / 100.0;
#endif
    gfMoonCore = (-sun_world * moon_distance)
        - vec3(0.0, skyAltitude, 0.0);
    gfMoonIntersectionC = dot(gfMoonCore, gfMoonCore) - moon_r * moon_r;
    gfMoonInside = length(gfMoonCore) < moon_r ? 1.0 : 0.0;
    vec3 moonTangent = sunAxis - dot(sunAxis, sun_world) * sun_world;
    vec3 moonBasisY = normalize(moonTangent);
    gfMoonSunWorld = rotateVectorAroundAxis(sun_world, moonBasisY, moon_phase);
    gfMoonBasisZ = sun_world;
    gfMoonBasisY = moonBasisY;
    gfMoonBasisX = cross(gfMoonBasisY, gfMoonBasisZ);

#ifdef GF_EARTH_ADVANCE
    gfEarthPose = gfAdvanceEarthPose(gfEarthPoseLow, gfEarthCameraXZ);
#else
    // After deferred1 the current frame's pose is already in the LUT.
    gfEarthPose = gfReadEarthState(0);
#endif

    // Build columns using the original three transforms, not a replacement
    // rotation formula. The fragment stage only applies the resulting matrix.
    float angle = sunAngle * 2.0 * PI;
    float starSin = sin(-angle);
    float starCos = cos(-angle);
    gfStarRotation = mat3(
        calculateVertexStarColumn(vec3(1.0, 0.0, 0.0), sunAxis, starSin, starCos),
        calculateVertexStarColumn(vec3(0.0, 1.0, 0.0), sunAxis, starSin, starCos),
        calculateVertexStarColumn(vec3(0.0, 0.0, 1.0), sunAxis, starSin, starCos)
    );
    // Remove the globe atlas's initial 180-degree yaw. Transport the
    // celestial frame along the same path as the planet beneath the camera.
    vec4 pose = gfEarthPose;
    mat3 localToGlobe = mat3(gfEarthRotateVector(pose, vec3(1,0,0)),
                             gfEarthRotateVector(pose, vec3(0,1,0)),
                             gfEarthRotateVector(pose, vec3(0,0,1)));
    gfStarRotation *= mat3(-1,0,0, 0,1,0, 0,0,-1) * localToGlobe;

    #if defined(GRAFUN_COMPOSITE8) && defined(Sun_Bloom)
        // Fixed-coordinate texture reads use the same pass's current textures.
        // The old fragment UV was constant, so these reads use base LOD as well.
        // The visibility at the camera is frame-uniform; the original
        // composite8 fragment shader recomputed this complex cap intersection
        // for every screen pixel when the sun was behind the horizon.
        gfSunVisibilityAtCamera = sunAngle > 0.5
            ? sunCanReachPoint(vec3(0.0), sun_world) : 1.0;
        float center_depth = textureLod(depthtex0, vec2(0.5), 0.0).r;
        center_world = screenxyz_to_worldxyz(vec4(vec2(0.5), center_depth, 1.0));
        gfCameraShadow = gfHeadShadow();
        vec4 sun_pixel = gbufferProjection * vec4(sun_view, 1.0);
        sun_pixel /= sun_pixel.w;
        gfSunUv = sun_pixel.xy * 0.5 + 0.5;
        #if MOON_DISTANCE == 100
        vec4 moon_pixel = gbufferProjection * vec4(-sun_view, 1.0);
#else
        vec3 moonViewDirection = mat3(gbufferModelView) * normalize(gfMoonCore);
        vec4 moon_pixel = gbufferProjection * vec4(moonViewDirection, 1.0);
#endif
        moon_pixel /= moon_pixel.w;
        gfMoonUv = moon_pixel.xy * 0.5 + 0.5;
    #endif

    #ifdef GRAFUN_COMPOSITE9
        #ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
            // .a is promoted from the previous frame histogram in composite7.
    gfExposureDivisor = texelFetch(colortex14, ivec2(4, 1), 0).a;
        #else
            gfExposureDivisor = log2(sunk / GF_REFERENCE_LIGHT_SCALE);
        #endif
        #ifdef Vignette
            float fy = 1.0 / gbufferProjection[1][1];
            float fx = fy * aspectRatio;
            gfVignetteScale = vec2(fx, fy);
            #if Vignette_Type == 1
                gfVignetteStep = fy / viewHeight;
                gfVignetteNormalization = Vignette_integralRect(
                    vec3(0.0, 0.0, 1.0), gfVignetteStep);
            #endif
        #endif
    #endif

}

#endif // GRAFUN_VERTEX_STAGE
#endif // GRAFUN_VERTEX_COMMON_GLSL

#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#define GF_EARTH_ADVANCE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
const bool colortex1Clear = false;
out vec2 texcoord;
// One cache decision for both the sky and ocean tables.
flat out int gfSkyRefresh;
flat out vec4 gfSkyMetadata;
flat out float gfSkyMoonState;
flat out vec3 gfLutUp;
flat out vec3 gfLutForward;
flat out vec3 gfLutRight;
flat out vec2 gfLutAngles;

void main() {
    calculateVertexCommon();

    // Metadata is stored in alpha at the start of the first LUT row.
    // This sampler reads Iris's main texture while the pass writes the alt
    // texture.  Never sample the texture attached for drawing.
    float oldSignature = texelFetch(colortex13, ivec2(0, 0), 0).a;
    float oldSunAngle  = texelFetch(colortex13, ivec2(1, 0), 0).a;
    float oldHorizon   = texelFetch(colortex13, ivec2(2, 0), 0).a;
    float oldHeight    = texelFetch(colortex13, ivec2(3, 0), 0).a;
    float oldMoonState = texelFetch(colortex13, ivec2(4, 0), 0).a;
    float oldAtSeaLevel = texelFetch(colortex13, ivec2(5, 0), 0).a;

    float atSeaLevelNow = gfAtmosphereCameraPosition().y == MC_sealevel ? 1.0 : 0.0;
    vec3 up = normalize(-earth_core_position);
    float sunCosZenith = clamp(dot(normalize(sun_world), up), -1.0, 1.0);
    float sunAngleNow = acos(sunCosZenith);
    gfLutAngles = gfSkyNadirLimits();
    float horizonNow = PI - gfLutAngles.x;
    float heightNow = max(gfCameraRadius - MC_r, 0.0);
    float moonStateNow = sunAngle > 0.5 ? 1.0 : 0.0;

    // Tighter sun-angle threshold around dawn/dusk, where scattering changes
    // faster.  Height checks include both geometrical horizon and atmospheric
    // density: the horizon barely changes at high altitude even if density does.
    float sunThreshold = abs(sunCosZenith) < 0.15
        ? GF_SKYVIEW_TWILIGHT_THRESHOLD
        : GF_SKYVIEW_SUN_THRESHOLD;
    float heightThreshold = clamp(0.005 * heightNow, 5.0 / earth_factor, 100.0 / earth_factor);

    bool refresh =
        texelFetch(colortex13, ivec2(6, 0), 0).a != float(SUN_BRIGHTNESS) ||
        texelFetch(colortex13, ivec2(7, 0), 0).a != float(MOONLIGHT_BRIGHTNESS) ||
        frameCounter <= 1 ||
        oldSignature != GF_SKYVIEW_CACHE_SIGNATURE ||
        !(oldSunAngle >= 0.0 && oldSunAngle <= PI) ||
        !(oldHorizon >= 0.0 && oldHorizon <= PI) ||
        !(oldHeight >= 0.0) ||
        (oldHeight >= MC_atom_height) != (gfCameraRadius >= MC_ar) ||
        oldMoonState != moonStateNow ||
        oldAtSeaLevel != atSeaLevelNow ||
        abs(sunAngleNow - oldSunAngle) > sunThreshold ||
        abs(horizonNow - oldHorizon) > GF_SKYVIEW_HORIZON_THRESHOLD ||
        abs(heightNow - oldHeight) > heightThreshold;
    // Used by all LUT texels but independent of their texture coordinates.
#ifdef AIRGLOW
    // Keep the baked and direct weights complementary across cache reuse.
    refresh = refresh || gfDirectAirglowWeight(heightNow) != gfDirectAirglowWeight(oldHeight);
#endif
    gfSkyViewBasis(gfLutUp, gfLutForward, gfLutRight);
#ifdef GF_STAR_SCATTERING
    // Track the celestial frame in LUT coordinates, including travel at fixed time.
    vec3 oldUp, oldForward;
    for (int k = 0; k < 3; ++k) {
        oldUp[k] = texelFetch(colortex13, ivec2(8+k, 0), 0).a;
        oldForward[k] = texelFetch(colortex13, ivec2(11+k, 0), 0).a;
    }
    refresh = refresh || distance(oldUp, gfStarRotation * gfLutUp) > radians(0.1)
                      || distance(oldForward, gfStarRotation * gfLutForward) > radians(0.1);
#endif

    gfSkyRefresh = refresh ? 1 : 0;
    gfSkyMetadata = vec4(sunAngleNow, horizonNow, heightNow, atSeaLevelNow);
    gfSkyMoonState = moonStateNow;

	gl_Position = ftransform();
	texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}

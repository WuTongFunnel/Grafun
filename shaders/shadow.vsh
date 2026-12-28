#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
#include "/lib/shadow_passthrough.glsl"
#ifdef GF_USE_NV_SHADOW_PASS
out GfCasterData { GF_CASTER_FIELDS } gfCaster;
#define gfCasterTex gfCaster.uv
#define gfCasterColor gfCaster.tint
#define gfCasterWater gfCaster.water
#define gfCasterXZ gfCaster.worldXZ
#else
out vec2 gfCasterTex;
out vec4 gfCasterColor;
flat out float gfCasterWater;
out vec2 gfCasterXZ;
#endif
out vec3 gfCasterClip;
out vec3 gfCasterFlatNormal;
attribute vec4 mc_Entity;
#ifdef GF_VOXEL_RT
out vec3 gfVoxelFlat;
out float gfVoxelBlockLight;
#endif
#ifdef GF_DUAL_WATER_SHADOW
#include "/lib/water_shadow_space.glsl"
#include "/lib/water_shadow_layers.glsl"
uniform int renderStage;
out vec4 gfSecondVertex;
flat out int gfSecondKind;
out vec2 gfSecondPlane;
out vec3 gfPreviousCoord;
flat out vec3 gfPreviousLight;

// Project the caster itself, including camera-relative spherical bending,
// into the view that produced the last surface. A stale tag means no cast.
void gfProjectPreviousWater(vec3 p)
{
    int prev = frameCounter - 1;
    if (imageLoad(gfWaterLayers, gfWaterHeader).r != gfWaterFrameTag(prev)) return;
    vec3 previousLight, camera;
    for (int i = 0; i < 3; ++i) {
        previousLight[i] = gfWaterDepthAt(gfWaterHeader + ivec2(i+1, 0));
        camera[i] = gfWaterDepthAt(gfWaterHeader + ivec2(i+4, 0));
    }
    vec3 activeLight = gfWaterActiveLightDirection();
    vec3 move = cameraPosition - camera;
    if (!(previousLight.y > 0.0) || dot(normalize(previousLight), activeLight) < 0.999 ||
        any(greaterThanEqual(abs(move), vec3(max(far, 1.0))))) return;
    vec3 pos = gfBendAt(p + move, camera.y);
    mat3 frame = gfWaterShadowFrame(previousLight);
    gfPreviousLight = frame[2];
    gfPreviousCoord = vec3(gfWaterShadowPlaneAt(frame, pos, camera),
                           gfWaterClipZ(frame, pos) * 0.5 + 0.5);
}
#endif

void main()
{
    gfCasterWater = int(mc_Entity.x + 0.5) == 10003 ? -1.0 : (mc_Entity.y == 1.0 ? 1.0 : 0.0);
    gfCasterTex = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    gfCasterColor = gl_Color;
#ifdef IRIS_VULKAN
    // Recover camera-relative coordinates in view space, before Iris remaps clip Z.
    vec4 p = shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex);
#else
    vec4 p = shadowModelViewInverse * shadowProjectionInverse * ftransform();
#endif
#ifdef GF_VOXEL_RT
    gfVoxelFlat = p.xyz;
    vec2 lm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    gfVoxelBlockLight = clamp((lm.x * 32.0 - 1.0) / 30.0, 0.0, 1.0);
#endif
    gfCasterXZ = p.xz + cameraPosition.xz;
    gfCasterFlatNormal = mat3(shadowModelViewInverse) * (gl_NormalMatrix * gl_Normal);
    vec4 fp = spherical_mapping(p);
    gl_Position = shadowProjection * shadowModelView * fp;
    gfCasterClip = gl_Position.xyz;
    gl_Position.xyz = distortShadowClipPos(gl_Position.xyz);
#ifdef GF_DUAL_WATER_SHADOW
    // Capture opaque casters and the top of the liquid, never glass or sides.
    bool translucent = renderStage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT;
    bool top = gfCasterWater > 0.5 && gl_Normal.y > 0.5;
    vec3 activeLight = gfWaterActiveLightDirection();
    gfSecondKind = translucent ? (top ? 2 : 0) : 1;
    // The custom orthographic map must follow the same celestial body as
    // Iris' current shadow pass, not the astronomical sun unconditionally.
    if (activeLight.y <= 0.0) gfSecondKind = 0;
    gfSecondVertex = vec4(0.0);
    gfSecondPlane = vec2(0.0);
    gfPreviousLight = vec3(0.0);
    gfPreviousCoord = vec3(0.0);
    if (gfSecondKind == 1) {
        gfProjectPreviousWater(p.xyz);
        if (gfPreviousLight.y <= 0.0) gfSecondKind = 0;
    }
    if (gfSecondKind != 0) {
        mat3 frame = gfWaterShadowFrame(activeLight);
        gfSecondPlane = gfWaterShadowPlane(frame, fp.xyz);
        gfSecondVertex = vec4(gfWaterShadowPixel(gfSecondPlane),
                              gfWaterClipZ(frame, fp.xyz), 2.0 / float(shadowMapResolution));
    }
#endif
}

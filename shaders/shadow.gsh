#version 450 compatibility
#include "/lib/shadow_nv_support.glsl"
#ifdef GF_NV_SHADOW_SUPPORTED
#extension GL_NV_geometry_shader_passthrough : require
#endif
#include "/lib/00_globals.glsl"
#include "/lib/shadow_passthrough.glsl"
layout(triangles) in;
#ifdef GF_DUAL_WATER_SHADOW
layout(triangle_strip, max_vertices = 6) out;
in vec4 gfSecondVertex[];
flat in int gfSecondKind[];
flat out int gfWaterPass;
in vec2 gfSecondPlane[];
in vec3 gfPreviousCoord[];
flat in vec3 gfPreviousLight[];
out vec2 gfWaterPlane;
flat out vec4 gfSlopeX;
flat out vec4 gfSlopeY;
out vec3 gfHistoryCoord;
flat out vec3 gfHistoryLight;
#elif defined(GF_USE_NV_SHADOW_PASS)
layout(passthrough) in gl_PerVertex { vec4 gl_Position; } gl_in[];
layout(passthrough) in GfCasterData { GF_CASTER_FIELDS } gfCaster[];
#else
layout(triangle_strip, max_vertices = 3) out;
#endif
#ifndef GF_USE_NV_SHADOW_PASS
in vec2 gfCasterTex[];
in vec4 gfCasterColor[];
flat in float gfCasterWater[];
in vec2 gfCasterXZ[];
#endif
in vec3 gfCasterClip[];
in vec3 gfCasterFlatNormal[];
flat out vec3 gfShadowWaterBaseNormal;
flat out vec3 gfFacePointClip;
flat out vec3 gfShadowFaceNormal;
#ifndef GF_USE_NV_SHADOW_PASS
out vec2 texcoord;
out vec4 glcolor;
flat out float isWater;
out vec2 gfShadowWorldXZ;
#endif

#ifdef GF_VOXEL_RT
#ifdef GF_USE_NV_SHADOW_PASS
#define GF_CAPTURE_UV(i) gfCaster[i].uv
#define GF_CAPTURE_TINT(i) gfCaster[i].tint
#else
#define GF_CAPTURE_UV(i) gfCasterTex[i]
#define GF_CAPTURE_TINT(i) gfCasterColor[i]
#endif
#include "/lib/voxel_capture.glsl"
#endif

void main()
{
#ifdef GF_VOXEL_RT
    gfCaptureVoxelFace();
#endif
    // Orthographic projection. Use pre-warp edges in light-view block units.
    mat3 inv = mat3(shadowProjectionInverse);
    vec3 face = cross(inv * (gfCasterClip[1] - gfCasterClip[0]),
                      inv * (gfCasterClip[2] - gfCasterClip[0]));
    face *= inversesqrt(max(dot(face, face), 1e-30));
#ifdef GF_USE_NV_SHADOW_PASS
    gfFacePointClip = gfCasterClip[0];
    gfShadowFaceNormal = face;
    gfShadowWaterBaseNormal = gfCasterFlatNormal[0];
#else
    // First projection is the original full-size air shadow.
    for (int i = 0; i < 3; ++i) {
        gl_Position = gl_in[i].gl_Position;
        texcoord = gfCasterTex[i];
        glcolor = gfCasterColor[i];
        isWater = gfCasterWater[i];
        gfShadowWorldXZ = gfCasterXZ[i];
#ifdef GF_DUAL_WATER_SHADOW
        gfWaterPass = 0;
        gfWaterPlane = vec2(0.0);
        gfSlopeX = gfSlopeY = vec4(0.0);
        gfHistoryCoord = vec3(0.0);
        gfHistoryLight = vec3(0.0);
#endif
        gfFacePointClip = gfCasterClip[0];
        gfShadowFaceNormal = face;
        gfShadowWaterBaseNormal = gfCasterFlatNormal[0];
        EmitVertex();
    }
    EndPrimitive();
#ifdef GF_DUAL_WATER_SHADOW
    if (gfSecondKind[0] == 0 || gfSecondKind[1] != gfSecondKind[0] ||
        gfSecondKind[2] != gfSecondKind[0]) return;
    vec3 a = gfSecondVertex[0].xyz;
    vec3 b = gfSecondVertex[1].xyz;
    vec3 c = gfSecondVertex[2].xyz;
    vec2 lo = min(a.xy, min(b.xy, c.xy)), hi = max(a.xy, max(b.xy, c.xy));
    if (any(lessThan(hi, vec2(0.0))) ||
        any(greaterThanEqual(lo, vec2(shadowMapResolution)))) return;

    // Undo warped barycentric interpolation for both views at the same
    // texel center. The four components are window depth and history XYZ.
    vec2 ab = gfSecondPlane[1] - gfSecondPlane[0];
    vec2 ac = gfSecondPlane[2] - gfSecondPlane[0];
    float area = ab.x * ac.y - ab.y * ac.x;
    if (abs(area) < 1e-15) return;
    vec4 db = vec4(0.5 * (b.z - a.z), gfPreviousCoord[1] - gfPreviousCoord[0]);
    vec4 dc = vec4(0.5 * (c.z - a.z), gfPreviousCoord[2] - gfPreviousCoord[0]);
    vec4 slopeX = (ac.y * db - ab.y * dc) / area;
    vec4 slopeY = (ab.x * dc - ac.x * db) / area;

    // Use the full air shadow viewport for the water projection. All
    // second-pass fragments write only the custom image and then discard.
    for (int i = 0; i < 3; ++i) {
        vec4 q = gfSecondVertex[i];
        gl_Position = vec4(q.xy * q.w - 1.0, q.z, 1.0);
        gfWaterPlane = gfSecondPlane[i];
        gfSlopeX = slopeX;
        gfSlopeY = slopeY;
        gfHistoryCoord = gfPreviousCoord[i];
        gfHistoryLight = gfPreviousLight[i];
        gfWaterPass = gfSecondKind[0];
        texcoord = gfCasterTex[i];
        glcolor = gfCasterColor[i];
        isWater = gfCasterWater[i];
        gfShadowWorldXZ = gfCasterXZ[i];
        gfFacePointClip = gfCasterClip[0];
        gfShadowFaceNormal = face;
        gfShadowWaterBaseNormal = gfCasterFlatNormal[0];
        EmitVertex();
    }
    EndPrimitive();
#endif
#endif
}

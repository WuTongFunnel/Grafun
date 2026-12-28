#version 450 compatibility
#define GRAFUN_VERTEX_STAGE
#define GRAFUN_COMPOSITE8
#define GRAFUN_COMPOSITE9
#include "/lib/09_vertex_common.glsl"
#include "/lib/function.glsl"
#ifdef TAA
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 previousCameraPosition;
uniform mat4 dhPreviousProjection;
#endif

out vec2 texcoord;
flat out float gfExposureScale;
#ifdef TAA
flat out vec4 gfSavedPreJitterState;
flat out int gfHistoryAligned;
bool gfMat4Equal(mat4 a, mat4 b)
{
    return all(equal(a[0], b[0])) && all(equal(a[1], b[1]))
        && all(equal(a[2], b[2])) && all(equal(a[3], b[3]));
}
#endif

#ifdef Sun_Bloom
flat out vec3 gfLensSunlight, gfLensMoonTransfer;
// The near shadow map cannot see a mountain or canopy beyond its caster radius.
// Test the actual projected solar disc against current opaque scene depth.
float gfVisibleSolarDisc()
{
    vec3 v=normalize(mat3(gbufferModelView)*sun_world);
    vec3 tangent=normalize(cross(v,abs(v.y)<0.99?vec3(0.0,1.0,0.0):vec3(1.0,0.0,0.0)));
    vec3 bitangent=cross(v,tangent);
    float radius=tan(radians(0.25))*0.8;
    ivec2 size=textureSize(depthtex1,0);
    float visible=0.0;
    for(int i=0;i<9;++i){
        float a=6.28318530718*float(i-1)/8.0;
        vec3 r=i==0?v:normalize(v+radius*(cos(a)*tangent+sin(a)*bitangent));
        vec4 clip=gbufferProjection*vec4(r,0.0);
        if(clip.w<=1e-6){visible+=1.0;continue;}
        vec2 uv=0.5+0.5*clip.xy/clip.w;
#ifdef TAA
        uv+=0.5*djlitter;
#endif
        if(any(lessThan(uv,vec2(0.0)))||any(greaterThanEqual(uv,vec2(1.0)))){
            visible+=1.0;continue; // off-screen samples retain the existing map result.
        }
        ivec2 p=clamp(ivec2(uv*vec2(size)),ivec2(0),size-1);
        bool sky=texelFetch(depthtex1,p,0).r>=1.0;
#ifdef DISTANT_HORIZONS
        sky=sky&&texelFetch(dhDepthTex1,p,0).r>=1.0;
#endif
        visible+=float(sky);
    }
    return visible/9.0;
}
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/scene_positions.glsl"
#ifdef GF_DUAL_WATER_SHADOW
#include "/lib/water_shadow_query.glsl"
#endif
#include "/lib/water_absorption.glsl"
#include "/lib/water_fresnel.glsl"
#include "/lib/water_shadow_entry.glsl"
#ifdef GF_DUAL_WATER_SHADOW
flat out vec3 gfBloomSunDirection;
#endif

// Sample disc coverage and RGB transmission once per fullscreen vertex.
// Negative alpha tags the visible disc and carries its Fresnel transmission.
// Opaque hits on the disc count toward the area but contribute no light.
bool gfWaterLensSamples(vec2 sunUv, out vec3 transfer)
{
    vec2 jitter = vec2(0.0);
#ifdef TAA
    jitter = 0.5 * djlitter;
#endif
    ivec2 size = textureSize(colortex0, 0);
    ivec2 center = ivec2(floor((sunUv + jitter) * vec2(size)));
    if (any(lessThan(center, ivec2(-1))) || any(greaterThan(center, size))) return false;

    vec3 sum = vec3(0.0);
    float samples = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            ivec2 p = center + ivec2(x, y);
            if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) continue;
            vec3 pos = gfFrontPosition(p);
            if (dot(pos, pos) <= 1e-8) continue;
            float interfaceT = -texelFetch(colortex9, p, 0).r;
            if (interfaceT > 0.0) {
                sum += onlyafterT(pos, sun_world) * interfaceT * gfWaterTransmission(length(pos));
            } else {
                // Match composite4's precise ray at the disc rim, including TAA.
                vec3 dir = normalize(pos);
#ifdef GF_DUAL_WATER_SHADOW
                dir = gfFlatWaterAirRay(dir);
#endif
                if (!gfInsideSunDisc(dir)) continue;
            }
            samples += 1.0;
        }
    }
    if (samples == 0.0) return false;
    transfer = sum / samples;
    return true;
}

// Resolve an offscreen or subpixel disc from the shadow maps. Use the same
// Fresnel and RGB extinction as for visible solar pixels.
vec3 gfWaterLensFallback(vec3 waterDir)
{
    vec3 visibility = gfCameraShadow;
    float path;
    vec3 entry;
#ifdef GF_DUAL_WATER_SHADOW
    GfWaterRay ray;
    if (gfWaterRayAt(vec3(0.0), gfPointReceiver(), gfWaterActiveLightDirection(), ray)) {
        path = ray.path;
        entry = ray.entryPos;
        visibility = ray.visibility * gfPointShadow(ray.airClip);
    } else
#endif
    {
        vec4 clip = shadowProjection * shadowModelView[3];
        vec4 caster;
        float airPath;
        if (!gfWaterShadowEntry(clip, caster, airPath)) return vec3(0.0);
        path = airPath * sun_world.y / max(waterDir.y, 1e-6);
        entry = waterDir * path;
    }
#ifdef GRAFUN_REFLECTIONS
    visibility *= 1.0 - grafunWaterFresnel(waterDir.y);
#endif
    return visibility * onlyafterT(entry, sun_world) * gfWaterTransmission(path);
}
#endif
#endif

void main() {
    calculateVertexCommon();
#ifdef TAA
    // Frame-uniform state. Sampling it once per vertex avoids repeating the
    // same colortex14 fetch in every TAA fragment.
    gfSavedPreJitterState = texelFetch(colortex14, ivec2(6, 1), 0);
    // With an identical previous/current camera pose, every 3D point has the
    // same unjittered projection and the jitter compensation is the identity.
    // Restrict this fast path to valid history; moving views keep full
    // reprojection below.
    bool aligned = gfSavedPreJitterState.a > 0.5 && gfSavedPreJitterState.z == gfHdrHistoryTag
        && all(equal(cameraPosition, previousCameraPosition))
        && gfMat4Equal(gbufferModelView, gbufferPreviousModelView)
        && gfMat4Equal(gbufferProjection, gbufferPreviousProjection);
#ifdef DISTANT_HORIZONS
    aligned = aligned && gfMat4Equal(dhProjection, dhPreviousProjection);
#endif
    gfHistoryAligned = aligned ? 1 : 0;
#endif
    gfExposureScale = 0.18 / pow(2.0, gfExposureDivisor - GRAFUN_EXPOSURE_COMPENSATION);
#ifdef Sun_Bloom
#ifdef GF_DUAL_WATER_SHADOW
    gfBloomSunDirection = sun_world;
#endif
    vec3 transfer;
#if GF_WATER_RENDER_TYPE == 0
    if (isEyeInWater == 1) {
        transfer = vec3(0.0);
        if (sun_world.y > 0.0) {
            vec3 waterDir = sun_world;
#ifdef GF_DUAL_WATER_SHADOW
            waterDir = gfWaterSunDirection(sun_world);
            gfBloomSunDirection = waterDir;
#endif
            vec3 viewDir = mat3(gbufferModelView) * waterDir;
            vec4 projected = gbufferProjection * vec4(viewDir, 0.0);
            gfSunUv = abs(projected.w) > 1e-6 ? projected.xy / projected.w * 0.5 + 0.5 : vec2(-2.0);
            if (projected.w <= 1e-6 || !gfWaterLensSamples(gfSunUv, transfer))
                transfer = gfWaterLensFallback(waterDir);
        }
    } else
#endif
    {
        vec3 visibility = sunAngle > 0.5 ? vec3(gfSunVisibilityAtCamera) : gfCameraShadow;
        transfer = onlyafterT(vec3(0.0), sun_world) * visibility * gfVisibleSolarDisc();
    }
    // Integrated direct sunlight, in linear RGB. Exposure is applied in
    // gfApplyComposite10FromTaa after all lens shapes have been combined.
    gfLensSunlight = light_color * transfer;
    gfLensMoonTransfer = vec3(0.0);
    if (sunAngle > 0.5 && dot(center_world, gfMoonCore) > 0.0) {
        vec3 moonDir = normalize(gfMoonCore);
        gfLensMoonTransfer = gfCameraShadow * onlyafterT(vec3(0.0), moonDir)
            * sunCanReachPoint(vec3(0.0), moonDir);
    }
#endif
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}

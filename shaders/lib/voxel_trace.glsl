#include "/lib/voxel_grid.glsl"
layout(r32ui) readonly uniform uimage3D gfVoxelFaces;

// A short chord gives a direction in the flat Minecraft grid. The camera
// translation is applied only after unbending so long-range precision is kept.
vec3 gfVoxelFlatDir(vec3 curved, vec3 flatPoint, vec3 dir)
{
    return normalize(spherical_unmapping(curved + dir) - flatPoint);
}

float gfGridFade(vec3 point)
{
    vec3 margin = min(point, vec3(gfGridSize) - point);
    return smoothstep(0.0, 4.0, min(margin.x, min(margin.y, margin.z)));
}

struct GfVoxelHit {
    vec3 position;
    vec3 normal;
    uint material;
    float weight;
};

// Traverse crossed cell boundaries in order, testing the actual entry face.
// Parallel axes never advance. Step all tied axes together at edges/corners.
bool gfTraceVoxels(vec3 start, vec3 dir, float reach, out GfVoxelHit hit)
{
    ivec3 cell = ivec3(floor(start));
    if (!gfGridContains(cell)) return false;
    ivec3 stride = ivec3(sign(dir));
    vec3 delta = 1.0 / max(abs(dir), vec3(1e-8));
    vec3 next = (vec3(cell) + max(sign(dir), vec3(0.0)) - start) * sign(dir) * delta;
    next = mix(next, vec3(1e20), lessThan(abs(dir), vec3(1e-8)));
    // At most ceil(sqrt(3)*48)+3 crossings for a normalized ray.
    for (int i = 0; i < 88; ++i) {
        float t = min(next.x, min(next.y, next.z));
        if (t >= reach) break;
        int axis = next.x == t ? 0 : (next.y == t ? 1 : 2);
        bvec3 crossed = lessThanEqual(next, vec3(t + 1e-6));
        cell += ivec3(crossed) * stride;
        if (!gfGridContains(cell)) break;
        next += vec3(crossed) * delta;
        float faceSign = -float(stride[axis]);
        uint data = imageLoad(gfVoxelFaces, gfFaceAddress(cell, axis, faceSign)).r;
        if (data == 0u) continue;

        vec3 point = start + dir * t;
        hit.position = point - gfGridOffset();
        hit.normal = vec3(0.0);
        hit.normal[axis] = faceSign;
        hit.material = data;
        hit.weight = gfGridFade(point) * (1.0 - smoothstep(reach * 0.75, reach, t));
        return true;
    }
    return false;
}

// Test the local horizon in curved space. Both diffuse bounces use the
// same camera Sky View LUT, with direct solar/lunar lighting handled separately.
vec3 gfVoxelSky(vec3 origin, vec3 dir)
{
    if (dot(dir, gfLocalUp(origin)) <= 0.0) return vec3(0.0);
    return gfSampleSkyViewScattering(dir) + gfTransmittedStars(origin, dir);
}

// One additional cosine sample estimates sky irradiance at a hit.
// Fold vertical faces into the upper half of the lobe, halving the weight.
vec3 gfHitSkyIrradiance(GfVoxelHit hit)
{
    vec3 n = hit.normal;
    if (n.y < 0.0) return vec3(0.0);
    vec2 seed = gl_FragCoord.xy + hit.position.xz * 11.0 + hit.position.y * vec2(3.0, 7.0);
    vec2 xi = fract(vec2(dot(seed, vec2(0.75487767, 0.56984029)),
                         dot(seed, vec2(0.438289, 0.328173))));
#ifdef GF_VOXEL_FRAME_PHASE
    xi = fract(xi + float(frameCounter & 63) * vec2(19.0, 41.0) / 64.0);
#endif
    float phi = 2.0 * PI * xi.y;
    vec3 u = n.y > 0.0 ? vec3(1,0,0) : vec3(0,1,0);
    vec3 dir = n * sqrt(1.0 - xi.x) + sqrt(xi.x) * (u*cos(phi) + cross(n,u)*sin(phi));
    dir.y = abs(dir.y);
    GfVoxelHit blocker;
    vec3 start = hit.position + gfGridOffset() + n * 0.035;
    float visible = 1.0;
    if (gfTraceVoxels(start, dir, float(GF_VOXEL_DISTANCE), blocker))
        visible -= blocker.weight;
    if (visible <= 0.0) return vec3(0.0);
    vec3 origin = gfBendAt(hit.position, cameraPosition.y);
    vec3 skyDir = normalize(gfBendAt(hit.position + dir, cameraPosition.y) - origin);
    return (n.y > 0.0 ? PI : 0.5 * PI) * visible * gfVoxelSky(origin, skyDir);
}

// Outgoing Lambertian radiance at the secondary hit. The shadow map is in
// curved space; use the actual sub-block hit for its lookup, not a cell center.
vec3 gfVoxelRadiance(GfVoxelHit hit)
{
    vec3 albedo = pow(unpackUnorm4x8(hit.material).rgb, vec3(2.2));
    float block = float((hit.material >> 24u) & 15u) / 15.0;
    vec3 n = hit.normal;
    vec3 irradiance = gfHitSkyIrradiance(hit);
    float b = block * block;
    irradiance += blocklightColor * (smoothstep(0.0, 1.0, b) * b);

    vec3 lightDir = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    vec3 bentNormal = gfBendNormal(hit.position, n);
    float cosine = dot(bentNormal, lightDir);
    if (cosine > 0.0) {
        vec3 bent = gfBendAt(hit.position, cameraPosition.y);
        vec4 clip = shadowProjection * (shadowModelView * vec4(bent, 1.0));
        // This is a grid intersection, not a quantized camera-depth sample.
        GfShadowReceiver receiver = GfShadowReceiver(bentNormal, vec3(0.0), true, vec2(0.0));
        int row = dot(lightDir, sun_world) > 0.0 ? 1 : 2;
        vec3 direct = texelFetch(colortex14, ivec2(3, row), 0).rgb;
        irradiance += direct * cosine * gfReceiverShadow(clip, receiver);
    }
    return albedo * irradiance / PI;
}

vec4 gfVoxelReflection(vec3 surface, vec3 normal, vec3 reflected)
{
    vec3 p = spherical_unmapping(surface);
    vec3 start = p + gfGridOffset();
    float fade = gfGridFade(start);
    if (fade <= 0.0) return vec4(0.0);
    vec3 dir = gfVoxelFlatDir(surface, p, reflected);
    start += 0.035 * gfVoxelFlatDir(surface, p, normal);
    GfVoxelHit hit;
    if (!gfTraceVoxels(start, dir, 48.0, hit)) return vec4(0.0);
    return vec4(gfVoxelRadiance(hit), hit.weight * fade);
}

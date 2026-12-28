// Cosine sampling gives E = PI * mean(L). Visibility and radiance
// use the same direction, including at the edge of the voxel volume.
vec3 gfVoxelDiffuse(vec3 surface, vec3 normal, bool traceLocal)
{
    if (!(dot(normal, normal) > 0.5)) return vec3(0.0);
    vec3 p = spherical_unmapping(surface);
    vec3 start = p + gfGridOffset();
    float fade = traceLocal ? gfGridFade(start) : 0.0;
    vec3 n = normal;
    if (fade > 0.0)
        start += gfVoxelFlatDir(surface, p, normal) * 0.035;
    vec3 axis = abs(n.y) < 0.99 ? vec3(0,1,0) : vec3(0,0,1);
    vec3 u = normalize(cross(axis, n)), v = cross(n, u);


    // Stratified radius and golden-angle azimuth. The pixel seed is always used.
    float seed = fract(52.9829189 * fract(dot(floor(gl_FragCoord.xy), vec2(0.06711056, 0.00583715))));
    vec2 shift = vec2(seed, fract(17.0 * seed));
#ifdef GF_VOXEL_FRAME_PHASE
    shift = fract(shift + float(frameCounter & 63) * vec2(47.0, 27.0) / 64.0);
#endif
    vec3 sum = vec3(0.0);
    const float invCount = 1.0 / float(GF_VOXEL_RAYS);
    for (int i = 0; i < GF_VOXEL_RAYS; ++i) {
        float r2 = (float(i) + shift.x) * invCount;
        float phi = (2.0 * PI) * fract(shift.y + float(i) * 0.61803399);
        vec3 ray = n * sqrt(1.0 - r2) + sqrt(r2) * (u * cos(phi) + v * sin(phi));
        float weight = 0.0;
        if (fade > 0.0) {
            vec3 flatRay = gfVoxelFlatDir(surface, p, ray);
            GfVoxelHit hit;
            if (gfTraceVoxels(start, flatRay, float(GF_VOXEL_DISTANCE), hit)) {
                weight = fade * hit.weight;
                sum += weight * gfVoxelRadiance(hit);
            }
        }
        if (weight < 1.0)
            sum += (1.0 - weight) * gfVoxelSky(surface, ray);
    }
    return sum * (PI * invCount);
}



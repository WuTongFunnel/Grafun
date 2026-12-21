#include "/lib/shadow_projection.glsl"

// Warping vertex XY changes the rasterizer's barycentric coordinates.
// Evaluate depth on the original triangle at the inverse-warped texel
// center. Both plane methods compare depths in this linear projection.
float gfShadowCasterDepth(vec3 pointClip, vec3 face)
{
    vec2 xy;
    if (!gfShadowUnwarp(gl_FragCoord.xy * (2.0 / float(shadowMapResolution)) - 1.0, xy))
        discard;
    if (abs(face.z) < 1e-6) return gl_FragCoord.z;
    vec2 delta = mat2(shadowProjectionInverse) * (xy - pointClip.xy);
    float z = pointClip.z - shadowProjection[2][2] * dot(face.xy, delta) / face.z;
    return z * (0.5 * gfShadowDepthScale) + 0.5;
}

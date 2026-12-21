#ifndef GRAFUN_EARTH_ROTATION_GLSL
#define GRAFUN_EARTH_ROTATION_GLSL

// Row 0 of the RGBA32F sky LUT uses alpha 0..13 for sky metadata.
// Alpha 14..26 stores the pose, its rounding residual, camera XZ and a tag.
// deferred1 updates these even when the scattering RGB is reused.
const int GF_EARTH_STATE_X = 14;
const float GF_EARTH_SIGNATURE = 1048576.0 + float(EARTH_RADIUS_SCALE);

vec4 gfReadEarthState(int offset)
{
    vec4 value;
    for (int i = 0; i < 4; ++i)
        value[i] = texelFetch(colortex13, ivec2(GF_EARTH_STATE_X + offset + i, 0), 0).a;
    return value;
}

vec3 gfEarthRotateVector(vec4 q, vec3 v)
{
    vec3 t = 2.0 * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

#ifdef GF_EARTH_ADVANCE
// Only the two fullscreen vertex passes before the sky LUT flip advance it.
uniform ivec3 cameraPositionInt;
uniform vec3 cameraPositionFract;

dvec4 gfEarthQuatMul(dvec4 a, dvec4 b)
{
    return dvec4(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz),
                 a.w * b.w - dot(a.xyz, b.xyz));
}

// The increment is expressed in the transported local frame.
// World +X is west, -Z is north. Reduce long journeys before float trig.
dvec4 gfEarthLocalStep(dvec2 travel)
{
    // At walking speed sin(float(halfAngle)) can round to zero on the GPU.
    // Evaluate sin(h)/h and cos(h) directly for small steps, including zero.
    dvec3 halfTurn = dvec3(travel.y, 0.0, -travel.x) * (0.5lf / double(MC_r));
    double h2 = dot(halfTurn, halfTurn);
    if (h2 < 1e-4lf)
    {
        double sinc = 1.0lf - h2 * (1.0lf / 6.0lf - h2 / 120.0lf);
        double cosine = 1.0lf - h2 * (0.5lf - h2 / 24.0lf);
        return dvec4(halfTurn * sinc, cosine);
    }

    const double tau = 6.283185307179586lf;
    double h = sqrt(h2);
    double angle = mod(2.0 * h, tau);
    if (angle > 0.5 * tau)
        angle -= tau;
    float halfAngle = float(0.5 * angle);
    dvec3 axis = halfTurn / h;
    return dvec4(axis * double(sin(halfAngle)), double(cos(halfAngle)));
}

vec4 gfAdvanceEarthPose(out vec4 residual, out vec4 cameraXZ)
{
    // Preserve Iris's unshifted sub-block position even beyond 2^24 blocks.
    vec2 whole = vec2(cameraPositionInt.xz);
    cameraXZ = vec4(whole, vec2(cameraPositionInt.xz - ivec2(whole)) + cameraPositionFract.xz);
    float tag = texelFetch(colortex13, ivec2(GF_EARTH_STATE_X + 12, 0), 0).a;
    vec4 high = gfReadEarthState(0);
    residual = gfReadEarthState(4);
    vec4 last = gfReadEarthState(8);
    bool valid = tag == GF_EARTH_SIGNATURE && abs(dot(high, high) - 1.0) < 1e-5
              && all(lessThan(abs(residual), vec4(1e-6)))
              && !any(isnan(last)) && !any(isinf(last));

    // On initialization, follow a single great circle from the atlas origin.
    dvec4 pose = dvec4(0.0, 1.0, 0.0, 0.0);
    dvec2 travel = dvec2(cameraXZ.xy) + dvec2(cameraXZ.zw);
    if (valid)
    {
        if (all(equal(cameraXZ, last)))
            return high;
        pose = dvec4(high) + dvec4(residual);
        travel -= dvec2(last.xy) + dvec2(last.zw);
    }

    // A walking step on a full-size Earth can be smaller than one float ULP.
    dvec4 nextPose = normalize(gfEarthQuatMul(pose, gfEarthLocalStep(travel)));
    precise vec4 rounded = vec4(nextPose);
    residual = vec4(nextPose - dvec4(rounded));
    return rounded;
}
#endif

#endif

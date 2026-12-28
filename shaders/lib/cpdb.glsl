// CPDB intersects the line through P with the caster plane at Ps.
// RPDB intersects the line through Ps with the receiver plane at P.
// In orthographic light-view space L = +Z and distances are in blocks.
#if GF_SHADOW_BIAS_TYPE == 2
// Work relative to P, so the receiver plane is dot(Nr, X) = 0.
// X(t) = (Ps - P) + t L. The signed offset from Ps to the hit is t.
// The caller handles parallel rays before dividing by dot(Nr, L).
float gfRpdbHitOffset(vec3 receiverNormal, vec3 sampleFromReceiver)
{
    return dot(receiverNormal, -sampleFromReceiver) / receiverNormal.z;
}
#elif GF_SHADOW_BIAS_TYPE == 1
// Never form a transparent tangent using a neighboring opaque texel.
float gfCpdbNeighbor(ivec2 p, ivec2 size, bool transparent)
{
    if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size))) return 1.0;
    float solid = texelFetch(shadowtex1, p, 0).r;
    if (!transparent) return solid;
    float front = texelFetch(shadowtex0, p, 0).r;
    return front < solid ? front : 1.0;
}

// Choose the smaller depth jump on each axis and undo the nonlinear warp
// before taking the cross product. Return the offset from Ps, not from P.
vec3 gfCpdbTangent(ivec2 p, ivec2 size, ivec2 axis, vec2 xy, float z, bool transparent)
{
    float a = gfCpdbNeighbor(p - axis, size, transparent);
    float b = gfCpdbNeighbor(p + axis, size, transparent);
    if (a >= 1.0 && b >= 1.0) return vec3(0.0);
    bool left = b >= 1.0 || (a < 1.0 && abs(a - z) < abs(b - z));
    vec2 neighbor;
    if (!gfShadowTexelXY(left ? p - axis : p + axis, size, neighbor)) return vec3(0.0);
    float dz = ((left ? a : b) - z) * (2.0 / gfShadowDepthScale);
    return mat3(shadowProjectionInverse) * vec3(neighbor - xy, dz);
}

// A depth-derived plane inherits the three samples' depth errors.
vec3 gfFitCasterPlane(vec3 delta, vec3 dx, vec3 dy, inout float depthError)
{
    vec3 n = cross(dx, dy);
    if (abs(n.z) > 1e-6 * length(n)) {
        vec2 w = vec2(dot(delta.xy, vec2(dy.y, -dy.x)),
                      dot(delta.xy, vec2(-dx.y, dx.x))) / n.z;
        depthError *= abs(1.0 + w.x + w.y) + abs(w.x) + abs(w.y);
    }
    return n;
}
#endif

// Both shadow projections supply Ps - P in their own orthonormal light frame.
// Surface receivers use the signed light-facing side; free-space points also
// bound the blocker to the finite light segment.
bool gfPlaneVisible(vec3 delta, vec3 n, GfShadowReceiver receiver,
                    float depthError, bool fitted, float maxDistance)
{
    bool parallel = abs(n.z) <= 1e-6 * length(n);
    // A free-space sample has no receiver plane. Keep the finite light-ray
    // segment test when its normal is zero (the usual gfPointReceiver).
    // A real surface parallel to the light rays cannot be crossed, so it
    // must not be classified as an occluder.
    if (!receiver.surface && parallel)
        return delta.z <= depthError || delta.z >= maxDistance;
    if (parallel) return true;

    float normalError = fitted ? 0.0 : dot(abs(n * delta), vec3(1.0 / 2048.0));
#if GF_SHADOW_BIAS_TYPE == 2
    float cameraTolerance = receiver.planeError.x;
#else
    float cameraTolerance = abs(dot(n, receiver.cameraError));
#endif
    float tolerance = abs(n.z) * depthError + cameraTolerance + normalError;
#if GF_SHADOW_BIAS_TYPE == 2
    // Phit = Ps + t L. A blocker toward the light has negative t in RPDB.
    // Algebraically equivalent to the signed intersection test, without
    // two per-tap divisions and with stable behavior at grazing angles.
    float forward = dot(n, delta) * sign(n.z);
    if (!receiver.surface) return forward <= tolerance || forward >= maxDistance * abs(n.z);
    return forward <= tolerance;
#else
    // Phit = P + t L. Scale by |N.L| to avoid division and keep the sign
    // invariant under flipping the caster normal.
    float projected = dot(n, delta);
    float forward = projected * sign(n.z);
    // A caster on the light-facing side blocks; one behind the receiver
    // must remain visible. The absolute-distance test incorrectly shadowed
    // both sides of the caster plane.
    if (receiver.surface) return forward <= tolerance;
    return forward <= tolerance || forward >= maxDistance * abs(n.z);
#endif
}

bool gfAirPlaneVisible(ivec2 p, ivec2 size, vec2 xy, float z, vec3 clip,
                       GfShadowReceiver receiver, bool transparent, float maxDistance)
{
    // Invert the difference before adding large world-space translations.
    precise float casterZ = fma(z, 2.0, -1.0) / gfShadowDepthScale;
    precise vec3 delta = mat3(shadowProjectionInverse) *
        vec3(xy - clip.xy, casterZ - clip.z);
    float depthError = gfShadowDepthUnit * gfShadowDepthRange();
#if GF_SHADOW_BIAS_TYPE == 1
    // A transparent front layer and the hidden solid need separate planes.
    vec3 n = vec3(0.0);
    if (!transparent) {
        vec4 face = texelFetch(shadowcolor1, p, 0);
        if (face.a > 0.5) n = face.xyz;
    }
    bool fitted = dot(n, n) < 0.5;
    if (fitted) {
        vec3 dx = gfCpdbTangent(p, size, ivec2(1, 0), xy, z, transparent);
        vec3 dy = gfCpdbTangent(p, size, ivec2(0, 1), xy, z, transparent);
        n = gfFitCasterPlane(delta, dx, dy, depthError);
    }
#else
    vec3 n = receiver.normal;
    bool fitted = !receiver.surface;
#endif
    return gfPlaneVisible(delta, n, receiver, depthError, fitted, maxDistance);
}

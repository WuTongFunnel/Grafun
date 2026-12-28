const float EPS = 1e-6;




// 单位球单个球冠立体角，halfAngle 为半张角（弧度）
float capSolidAngle(float halfAngle) {
    return 2.0 * PI * (1.0 - cos(halfAngle));
}
float intersectCapsSolidAngle(float alpha, float beta, float gamma) {
    alpha = clamp(alpha, 0.0, PI);
    beta  = clamp(beta,  0.0, PI);
    gamma = clamp(gamma, 0.0, PI);

    // 一个球冠覆盖整个球面，则交集等于另一个球冠
    if (alpha >= PI - EPS) return capSolidAngle(beta);
    if (beta  >= PI - EPS) return capSolidAngle(alpha);

    // 两轴几乎反向：背对背，无交集
    if (gamma >= PI - EPS) return 0.0;

    // 完全分离，无交集
    if (gamma >= alpha + beta - EPS) return 0.0;

    // 一个球冠完全包含另一个
    if (gamma <= abs(alpha - beta) + EPS)
        return capSolidAngle(min(alpha, beta));

    float sa = sin(alpha);
    float sb = sin(beta);
    float sg = sin(gamma);

    // 角度趋近0，保护除零
    if (sa < EPS || sb < EPS || sg < EPS) return 0.0;

    float lambdaA = acos(clamp(
        (cos(beta) - cos(alpha) * cos(gamma)) / (sa * sg),
        -1.0, 1.0));

    float lambdaB = acos(clamp(
        (cos(alpha) - cos(beta) * cos(gamma)) / (sb * sg),
        -1.0, 1.0));

    float lambdaP = acos(clamp(
        (cos(gamma) - cos(alpha) * cos(beta)) / (sa * sb),
        -1.0, 1.0));

    float omega = 2.0 * PI
                - 2.0 * (lambdaP
                       + lambdaA * cos(alpha)
                       + lambdaB * cos(beta));

    return clamp(omega, 0.0, capSolidAngle(min(alpha, beta)));
}
// Unit directional sunlight. Match the CUDA horizon test, including tangency.
float gfAirSunVisible(vec3 p, vec3 unitDir)
{
    vec3 radial = p - earth_core_position;
    float r = length(radial);
    if (r < MC_r) return 0.0;
    float horizon = -sqrt(max(0.0, (r - MC_r) * (r + MC_r)));
    return step(horizon, dot(radial, unitDir));
}

float sunCanReachPoint(vec3 P, vec3 sunDir)
{

    vec3 E = earth_core_position;
    vec3 v=normalize(E-P);
    float earth_distance = length(P - E);
    if (earth_distance < MC_r) return 0.0;
    float earth_halftheta = asin(clamp(MC_r / earth_distance, 0.0, 1.0));
    #if SUN_SIZE == 100
    float sun_halftheta=radians(0.25);
#else
    float sun_halftheta=radians(0.25 * float(SUN_SIZE) / 100.0);
#endif
    float sun_s=capSolidAngle(sun_halftheta);
    
    float dotVSun = dot(v, sunDir);
    dotVSun = clamp(dotVSun, -1.0, 1.0);
    float gamma = acos(dotVSun);
    
    float cross_s=intersectCapsSolidAngle(sun_halftheta,earth_halftheta,gamma);
    float sun_visible = sun_s - cross_s;
  
    return clamp(sun_visible / sun_s, 0.0, 1.0);
}

// Stable space sphere roots in radius units. The impact parameter avoids
// cancellation between two large squared distances at the planet limb.
vec2 gfSpaceRaySphere(vec3 origin, vec3 direction, float radius)
{
    vec3 offset = (origin - earth_core_position) / radius;
    float impact = length(cross(offset, direction));
    if (impact > 1.0) return vec2(-1.0);
    float halfChord = sqrt(max((1.0-impact)*(1.0+impact), 0.0));
    float along = -dot(offset, direction);
    return vec2(along - halfChord, along + halfChord) * radius;
}

vec2 intersectEarth(vec3 p, vec3 q)
{
    vec3 oc = q - earth_core_position;

    float b = dot(p, oc);
    float c = dot(oc, oc) - MC_ar * MC_ar;

    float delta = b * b - c;

    if (delta < 0.0)
        return vec2(-1.0);

    float s = sqrt(delta);

    return vec2(-b - s, -b + s);
}

vec4 opticalDepthColor(float cosvalue,float r)
{

float u=clamp(0.5*cosvalue+0.5,0.0,1.0),v=clamp((r-MC_r)/MC_atom_height,0.0,1.0);
vec4 ocolor=textureLod(transmittance,vec2(u,v),0.0);
//ocolor.rgb;
return ocolor;
}
vec2 intersectGround(vec3 ro, vec3 rd);

bool gfAirLookupGeometry(vec3 P, vec3 dir, out float mu, out float r)
{
    // dir is unit length at every call site; avoid repeating normalize per LUT lookup.
    vec3 OP = P - earth_core_position;
    r = length(OP);
    vec3 samplePoint = P;

    // If the sample starts inside the solid Earth, advance it to the
    // forward intersection with the ground sphere (the exit point).
    if (r < MC_r)
    {
        vec2 groundHit = intersectGround(P, dir);
        if (groundHit.y < 0.0)
            return false;

        samplePoint = P + dir * groundHit.y;
        OP = samplePoint - earth_core_position;
        r = length(OP);
    }

    if (r > MC_ar)
    {
        // Intersect the atmosphere sphere in the forward ray direction.
        float nt = gfSpaceRaySphere(samplePoint, dir, MC_ar).x;
        if (nt < 0.0)
            return false;

        samplePoint += nt * dir;
        OP = samplePoint - earth_core_position;
        r = length(OP);
    }

    vec3 up = OP / max(r, 1e-6);
    mu = dot(up, dir);

    return true;
}

vec4 getOpticalDepth(vec3 P, vec3 dir)
{
    float mu, r;
    if (!gfAirLookupGeometry(P, dir, mu, r)) return vec4(0.0);
    return opticalDepthColor(mu, r);
}

// Rayleigh 散射相函数
float rayleighPhase(float cosTheta)
{
    return (3.0 / (16.0 * PI)) *
           (1.0 + cosTheta * cosTheta);
}

vec2 intersectGround(vec3 ro, vec3 rd)
{
    vec3 oc = ro - earth_core_position;
    rd = normalize(rd);

    float b = dot(oc, rd);
    float c = dot(oc, oc) - MC_r * MC_r;

    float delta = b * b - c;

    // 不与地球相交
    if (delta < 0.0)
        return vec2(-1.0);

    float s = sqrt(delta);

    float t0 = -b - s; // 近交点
    float t1 = -b + s; // 远交点

    return vec2(t0, t1);
}

// Mie 散射相函数（Henyey-Greenstein）
float miePhase(float cosTheta)
{
    
    const float mie_g = 0.76;

    float g2 = mie_g * mie_g;
    float phaseBase = 1.0 + g2 - 2.0 * mie_g * cosTheta;

    return (1.0 / (4.0 * PI)) *
           (1.0 - g2) /
           (phaseBase * sqrt(phaseBase));
}
vec3 gfOzoneAt(float mu, float r)
{
    vec2 uv = vec2(
        clamp(0.5 * mu + 0.5, 0.0, 1.0),
        clamp((r - MC_r) / MC_atom_height, 0.0, 1.0)
    );

    return textureLod(ozone, uv, 0.0).rgb;
}
vec3 getOzoneOpticalDepth(vec3 P, vec3 dir)
{
    float mu, r;
    if (!gfAirLookupGeometry(P, dir, mu, r)) return vec3(0.0);
    return gfOzoneAt(mu, r);
}

vec4 gfAirDepthPair(vec3 P, vec3 dir, out vec3 ozoneTau)
{
    float mu, r;
    ozoneTau = vec3(0.0);
    if (!gfAirLookupGeometry(P, dir, mu, r)) return vec4(0.0);
    ozoneTau = gfOzoneAt(mu, r);
    return opticalDepthColor(mu, r);
}

vec3 onlyafterT(vec3 P, vec3 dir)
{
    vec3 ozoneTau;
    vec4 tau = gfAirDepthPair(P, dir, ozoneTau);

    return exp(-(
        tau.rgb +
        vec3(tau.a) +
        ozoneTau
    ));
}

vec4 grafunSegmentTau(vec3 segmentMid, vec3 rayDir, float ds, bool terrainSegment)
{
    const float k = 0.2886751345948129; // 1/(2*sqrt(3))
    vec3 p0 = segmentMid - rayDir * (ds * k);
    vec3 p1 = segmentMid + rayDir * (ds * k);
    float h0 = length(p0 - earth_core_position) - MC_r;
    float h1 = length(p1 - earth_core_position) - MC_r;
    if (terrainSegment) {
        h0 = max(h0, 0.0);
        h1 = max(h1, 0.0);
    }
    float rCol = 0.0;
    float mCol = 0.0;
    if (h0 >= 0.0 && h0 <= MC_atom_height) {
        rCol += exp(-h0 / (8000.0 / earth_factor));
        mCol += exp(-h0 / (1200.0 / earth_factor));
    }
    if (h1 >= 0.0 && h1 <= MC_atom_height) {
        rCol += exp(-h1 / (8000.0 / earth_factor));
        mCol += exp(-h1 / (1200.0 / earth_factor));
    }
    float km = ds * earth_factor * 0.0005; // meters -> km, average 2 samples
    return vec4(vec3(0.005802, 0.013558, 0.0331) * (rCol * km),
                0.001998 * (mCol * km));
}

vec4 grafunSegmentTau(vec3 segmentMid, vec3 rayDir, float ds)
{
    return grafunSegmentTau(segmentMid, rayDir, ds, false);
}
vec3 gfMultiScatterResponse(float mu, float radius)
{
    float h = clamp((radius - MC_r) / MC_atom_height, 0.0, 1.0);
    vec2 uv = vec2(clamp(0.5 * mu + 0.5, 0.0, 1.0), sqrt(h));
    return textureLod(multiscattering, uv, 0.0).rgb;
}

vec3 point_mulitscatter(vec3 p, vec3 lightDir)
{
    vec3 radial = p - earth_core_position;
    float radius = length(radial);
    return gfMultiScatterResponse(dot(radial / radius, lightDir), radius);
}
#include "/lib/airglow_scattering.glsl"
#include "/lib/night_scattering.glsl"
// Allocate quadratic intervals toward the lowest point of a space ray.
// The old near-camera distribution is retained below the atmosphere.
float gfSpaceDensitySample(float t, float closest)
{
    if (t <= closest && closest > 1e-6) {
        float x = 1.0 - t / closest;
        return closest * (1.0 - x*x);
    }
    if (closest < 1.0 - 1e-6) {
        float x = (t - closest) / (1.0 - closest);
        return closest + (1.0 - closest) * x*x;
    }
    return t;
}

const float GF_LOCAL_FOG_HEIGHT_FALLOFF = 0.05;
float gfLowAirWeight(float altitude)
{
    return 1.0 - smoothstep(2.0, 5.0, altitude * GF_LOCAL_FOG_HEIGHT_FALLOFF);
}

// Integral of 1-smoothstep(2,5,h/H) in scale-height units.
float gfLowAirIntegral(float x)
{
    float t = clamp((x - 2.0) / 3.0, 0.0, 1.0);
    return min(x, 2.0) + 3.0 * t * (1.0 - t*t*(1.0 - 0.5*t));
}

// A single orbital march interval can span the entire transition.
float gfLowAirFraction(float h0, float h1)
{
    vec2 x = vec2(h0, h1) * GF_LOCAL_FOG_HEIGHT_FALLOFF;
    if (min(x.x, x.y) >= 5.0) return 0.0;
    if (max(x.x, x.y) <= 2.0) return 1.0;
    if (abs(x.y-x.x) < 0.001) return gfLowAirWeight(0.5*(h0+h1));
    return clamp((gfLowAirIntegral(x.y)-gfLowAirIntegral(x.x))/(x.y-x.x), 0.0, 1.0);
}

vec3 Atomfog(
    vec3 color,
    vec3 startPos,
    vec3 endPos,
    int rm_t,
    bool quadraticSampling, out vec3 lowAir
)
{
    lowAir = vec3(0.0);
    float rm_all_l = length(endPos - startPos);

    if (rm_all_l/MC_atom_height <= 0.0 || rm_t <= 0)
        return color;

    vec3 rm_v = (endPos - startPos) / rm_all_l;
    bool spaceDensitySampling = quadraticSampling && gfCameraRadius >= MC_ar;
    float closest = spaceDensitySampling
        ? clamp(dot(earth_core_position - startPos, rm_v) / rm_all_l, 0.0, 1.0)
        : 0.0;


    float sun_view_cos = clamp(
        dot(rm_v, sun_world),
        -1.0,
        1.0
    );

    float sun_r_phase = rayleighPhase(sun_view_cos);
    float sun_m_phase = miePhase(sun_view_cos);

    // 仅当 sunangle > 0.5 时计算月光，避免白天执行月光相关开销。
    // sunangle 需要由当前光影包的全局 uniform / include 提供。
    bool moonEnabled = (MOONLIGHT_BRIGHTNESS != 0) && sunAngle > 0.5;
    float moon_r_phase = 0.0;
    float moon_m_phase = 0.0;

    if (moonEnabled)
    {
        // 月光沿 -sun_world 方向入射。
        float moon_view_cos = clamp(
            dot(rm_v, -sun_world),
            -1.0,
            1.0
        );
        moon_r_phase = rayleighPhase(moon_view_cos);
        moon_m_phase = miePhase(moon_view_cos);
    }

    vec3 allcolor =color;
#ifndef GF_FULL_SKY_RAYS
    vec3 pathT = vec3(1.0);
#endif

    // Local density supplies segment tau here. Only ozone needs endpoint LUTs.
    float farHeight = length(endPos - earth_core_position) - MC_r;
    vec3 Ozonebacksigema = getOzoneOpticalDepth(endPos, rm_v);
    for (int i = 0; i < rm_t; i++)
    {
        // Traverse from the far end toward the camera. Quadratic sampling
        // allocates shorter segments near the ray origin and longer segments
        // farther away; every segment keeps its true integration length.
        float u0;
        float u1;
        if (quadraticSampling)
        {
            float a = float(rm_t - 1 - i) / float(rm_t);
            float b = float(rm_t - i) / float(rm_t);
            u0 = spaceDensitySampling ? gfSpaceDensitySample(a, closest) : a*a;
            u1 = spaceDensitySampling ? gfSpaceDensitySample(b, closest) : b*b;
        }
        else
        {
            u0 = float(rm_t - 1 - i) / float(rm_t);
            u1 = float(rm_t - i) / float(rm_t);
        }

        float segmentStart = u0 * rm_all_l;
        float segmentEnd = u1 * rm_all_l;
        float segmentLength = segmentEnd - segmentStart;
        vec3 rm_p = startPos + rm_v * (0.5 * (segmentStart + segmentEnd));
        vec3 checkTp = startPos + rm_v * segmentStart;

        vec3 Ozonefrontsigema = getOzoneOpticalDepth(checkTp, rm_v);
        vec4 rm_p_sigema = grafunSegmentTau(rm_p, rm_v, segmentLength);
         vec3 Ozonerm_p_sigema = max(Ozonefrontsigema - Ozonebacksigema, vec3(0.0));

        vec3 ocolor = allcolor;
        vec3 scatter_color = vec3(0);

        vec3 p_suncolor = light_color * onlyafterT(rm_p, sun_world);
        vec3 p_mooncolor = vec3(0.0);
        if (moonEnabled)
        {
            p_mooncolor = moon_color * onlyafterT(rm_p, -sun_world);
        }

        vec3 rm_p_rT = exp(-rm_p_sigema.rgb);
        float rm_p_mT = exp(-rm_p_sigema.a);
     vec3 rm_p_OzoneT = exp(-Ozonerm_p_sigema);
        vec3 rm_p_T = rm_p_rT * rm_p_mT*rm_p_OzoneT;

        ocolor *= rm_p_T;

        float m_s = 0.92;
#ifndef GF_FULL_SKY_RAYS
        pathT *= rm_p_T;
#if defined(AIRGLOW) && defined(GF_AIRGLOW_SCATTERING) && AIRGLOW_BRIGHTNESS != 0
        scatter_color += gfAirglowSegment(rm_p, rm_p_sigema, Ozonerm_p_sigema, m_s, rm_p_T);
#endif
#endif

        float visble = gfAirSunVisible(rm_p, sun_world);
        float moon_visble = 0.0;
        if (moonEnabled)
        {
            moon_visble = sunCanReachPoint(rm_p, -sun_world);
        }

        // 太阳大气散射
        scatter_color +=
            (1 - rm_p_rT) * sun_r_phase * p_suncolor * visble;

        scatter_color += m_s * (1 - rm_p_mT) * sun_m_phase * p_suncolor * visble;
#ifndef Highscatter
        vec3 highscatter_color = light_color*point_mulitscatter(rm_p,sun_world)*((1 - rm_p_rT) + m_s * (1 - rm_p_mT) );
        scatter_color += highscatter_color;
#endif

        // 仅在 sunangle > 0.5 时累积月光散射。
        if (moonEnabled)
        {
            scatter_color +=
                (1 - rm_p_rT) * moon_r_phase * p_mooncolor * moon_visble;

            scatter_color +=
                m_s * (1 - rm_p_mT) * moon_m_phase * p_mooncolor * moon_visble;
#ifndef Highscatter
            vec3 moon_highscatter_color =  moon_color *point_mulitscatter(rm_p,-sun_world)*((1 - rm_p_rT) + m_s * (1 - rm_p_mT) );
            scatter_color += moon_highscatter_color;
            #endif
        }


        Ozonebacksigema=Ozonefrontsigema;
        float nearHeight = length(checkTp - earth_core_position) - MC_r;
        lowAir = lowAir * rm_p_T + scatter_color * gfLowAirFraction(nearHeight, farHeight);
        farHeight = nearHeight;
        allcolor = ocolor + scatter_color;
    }

#ifdef GF_FULL_SKY_RAYS
    allcolor += gfNightRay(startPos, rm_v, true);
#else
    // Remove the attenuated tail beyond a finite reflection/fog segment.
    allcolor += max(vec3(0.0), gfNightRay(startPos, rm_v, false)
                 - pathT * gfNightRay(endPos, rm_v, false));
#endif
    return allcolor;
}
vec3 Atomfog(vec3 color, vec3 a, vec3 b, int steps, bool quadratic)
{
    vec3 unused;
    return Atomfog(color, a, b, steps, quadratic, unused);
}

// Preserve the original uniform-step API for every existing caller.
vec3 Atomfog(vec3 color, vec3 startPos, vec3 endPos, int rm_t)
{
    return Atomfog(color, startPos, endPos, rm_t, false);
}

float pingpong(float t, float a)
{
    float m = mod(t, 2.0 * a);
    return a - abs(m - a);
}

// Earthpicture is a standard full-globe equirectangular atlas.
// gfEarthPose is the continuously transported local-to-globe frame.
// The quaternion remains continuous through both poles; latitude is never
// folded and the local east axis is never independently mirrored.
//
// A lat-long atlas has an unavoidable coordinate singularity at each pole.
// There longitude is undefined, so use the transported local east axis as
// the deterministic limiting meridian instead of evaluating atan(0, 0).
// V maps the COMPLETE geographic latitude range [-PI/2,+PI/2] to [0,1].
vec2 earthSphericalUV(vec3 localNormal)
{
    vec4 q = gfEarthPose;

    vec3 localN = normalize(localNormal);
    vec3 globeNormal = normalize(gfEarthRotateVector(q, localN));

    float horizontalRadius = length(globeNormal.xy);

    // Stable pole meridian from the same transported frame.
    // At a pole the local tangent axes lie in the globe's equatorial plane.
    vec3 poleReference = gfEarthRotateVector(q, vec3(1.0, 0.0, 0.0));
    vec2 poleReferenceXY = poleReference.xy;

    // A defensive fallback for orientations where transported local +X
    // happens to align with the geographic pole axis.
    if (dot(poleReferenceXY, poleReferenceXY) < 1e-8)
    {
        poleReference = gfEarthRotateVector(q, vec3(0.0, 0.0, 1.0));
        poleReferenceXY = poleReference.xy;
    }

    float poleLongitude = (dot(poleReferenceXY, poleReferenceXY) > 1e-12)
        ? atan(poleReferenceXY.x, poleReferenceXY.y)
        : 0.0;

    float longitude = (horizontalRadius > 1e-6)
        ? atan(globeNormal.x, globeNormal.y)
        : poleLongitude;

    float latitude = atan(globeNormal.z, horizontalRadius);

    // Preserve the existing horizontal atlas rotation and east/west sense.
    float u = fract(0.8 + longitude / (2.0 * PI));

    // Critical fix: 0.5 is the equator. 0.395 shifted the entire atlas
    // south by 18.9 degrees and made the 71.1-degree row become the north pole.
    float v = 0.5 + latitude / PI;

    // Never sample exactly V=0 or V=1: with GL_REPEAT this would blend the
    // north and south edges. Half-texel inset selects the actual pole row.
    float texHeight = float(max(textureSize(Earthpicture, 0).y, 1));
    float halfTexelV = 0.5 / texHeight;
    v = clamp(v, halfTexelV, 1.0 - halfTexelV);

    return vec2(u, v);
}


// Earth surface skylight retains the original hemisphere integration helpers.
// Forward declarations: definitions are intentionally retained below.
vec3 HammersleyCosHemisphereDir(uint i, uint sampleTotal, vec3 N);
vec3 subAtomfog(vec3 color, vec3 rayOrigin, vec3 pixel_world, float depth);

vec3 airglow(vec3 position, vec3 direction)
{
#if AIRGLOW_BRIGHTNESS == 0
    return vec3(0.0);
#else
    const float C557 = gfAirglowEmission557;
    const float C630 = gfAirglowEmission630;

    // 4-point Gauss-Legendre quadrature
    const float GX[4] = float[4](
        -0.8611363116,
        -0.3399810436,
         0.3399810436,
         0.8611363116
    );

    const float GW[4] = float[4](
        0.3478548451,
        0.6521451549,
        0.6521451549,
        0.3478548451
    );

    const float PROFILE_NORM = 2.392576;

    float worldToKm = earth_factor * 0.001;

    if (dot(direction, direction) < 1e-12)
        return vec3(0.0);

    vec3 dir = normalize(direction);
    vec3 oc = position - earth_core_position;

    float r0 = length(oc);

    if (r0 < MC_r - 1e-3)
        return vec3(0.0);

    float b = dot(oc, dir);
    float oc2 = dot(oc, oc);

    vec3 XYZ = vec3(0.0);

    for (int layer = 0; layer < 2; ++layer)
    {
        bool green = layer == 0;

        float minH = green ? 80.0 : 145.0;
        float maxH = green ? 112.0 : 355.0;

        float peak = green ? 96.0 : 250.0;
        float sigma = green ? 8.0 : 52.5;

        float C = green ? C557 : C630;

        vec3 CMF = green ? gfAirglowCMF557 : gfAirglowCMF630;

        float innerR = MC_r + minH / worldToKm;
        float outerR = MC_r + maxH / worldToKm;

        // Outer shell intersection
        float outerD =
            b * b - (oc2 - outerR * outerR);

        if (outerD <= 0.0)
            continue;

        float outerS = sqrt(outerD);

        float t0 = max(-b - outerS, 0.0);
        float t1 = -b + outerS;

        // Earth occlusion
        float groundD =
            b * b - (oc2 - MC_r * MC_r);

        if (groundD >= 0.0)
        {
            float groundNear =
                -b - sqrt(groundD);

            if (groundNear > 0.0)
                t1 = min(t1, groundNear);
        }

        if (t1 <= t0)
            continue;

        // Inner shell intersection
        float innerD =
            b * b - (oc2 - innerR * innerR);

        float innerNear = -1.0;
        float innerFar = -1.0;

        if (innerD >= 0.0)
        {
            float innerS = sqrt(innerD);

            innerNear = -b - innerS;
            innerFar  = -b + innerS;
        }

        // There can be two visible shell segments.
        for (int branch = 0; branch < 2; ++branch)
        {
            float segStart = t0;
            float segEnd = t1;

            if (innerD >= 0.0)
            {
                if (branch == 0)
                    segEnd = min(t1, innerNear);
                else
                    segStart = max(t0, innerFar);
            }
            else if (branch == 1)
            {
                continue;
            }

            if (segEnd <= segStart)
                continue;

            float mid = 0.5 * (segStart + segEnd);
            float halfLen = 0.5 * (segEnd - segStart);

            float pathIntegral = 0.0;

            for (int j = 0; j < 4; ++j)
            {
                float t = mid + halfLen * GX[j];

                vec3 P = position + dir * t;

                float h =
                    (length(P - earth_core_position) - MC_r)
                    * worldToKm;

                float x = (h - peak) / sigma;

                float density =
                    exp(-0.5 * x * x) /
                    (sigma * PROFILE_NORM);

                float dsKm =
                    halfLen * GX[j] * 0.0 +
                    halfLen * GW[j] * worldToKm;

                pathIntegral += density * dsKm;
            }

            XYZ += C * pathIntegral * CMF;
        }
    }

    // CIE XYZ -> Linear sRGB
    vec3 RGB = gfAirglowXYZToRGB * XYZ;

    vec3 radiance = onlyafterT(position,dir)*max(RGB, vec3(0.0));
#if AIRGLOW_BRIGHTNESS != 100
    radiance *= float(AIRGLOW_BRIGHTNESS) / 100.0;
#endif
    return radiance;
#endif
}


float gfSeaEpsilon() { return max(1e-4, abs(MC_r) * 1e-7); }

// Only move the optical query. Keep actual geometry for shadows and water.
vec3 gfAirSamplePosition(vec3 p)
{
    vec3 radial = p - earth_core_position;
    float r = length(radial);
    if (r >= MC_r) return p;
    return p + radial * ((MC_r + gfSeaEpsilon() - r) / max(r, 1e-6));
}

vec3 gfOceanScatter(vec3 origin, vec3 reflected, out vec3 lowAir)
{
    lowAir = vec3(0.0);
    float t = intersectEarth(reflected, origin).y;
    if (t <= 1e-4) return vec3(0.0);
    return Atomfog(vec3(0.0), origin, origin + t * reflected, 16, false, lowAir);
}

#ifdef GF_READ_OCEAN_VIEW
vec4 gfReadOceanView(vec3 dir);
#endif

// Bilinear filtering of the original Earth texture in its encoded color space.
// Wrap longitude and clamp latitude to preserve the atlas seam and poles.
vec3 gfFilteredEarthAtlas(vec2 uv)
{
    ivec2 size = max(textureSize(Earthpicture, 0), ivec2(1));
    vec2 coord = uv * vec2(size) - 0.5;
    ivec2 base = ivec2(floor(coord));
    vec2 f = fract(coord);
    int x0 = (base.x + size.x) % size.x;
    int x1 = (x0 + 1) % size.x;
    int y0 = clamp(base.y, 0, size.y - 1);
    int y1 = clamp(base.y + 1, 0, size.y - 1);
    vec3 c00 = texelFetch(Earthpicture, ivec2(x0, y0), 0).rgb;
    vec3 c10 = texelFetch(Earthpicture, ivec2(x1, y0), 0).rgb;
    vec3 c01 = texelFetch(Earthpicture, ivec2(x0, y1), 0).rgb;
    vec3 c11 = texelFetch(Earthpicture, ivec2(x1, y1), 0).rgb;
    return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
}

#include "/lib/sky_irradiance.glsl"
vec3 earth(
    vec3 groundPoint,
    vec3 viewDir
)
{
        vec3 normal = normalize(
        groundPoint - earth_core_position
    );

    // 直接对球面法线做球面经纬度映射，不再将球面展开为平面。
    // Earthpicture 应为标准的等距圆柱（经纬度）全球纹理。
    vec2 earthuv = earthSphericalUV(normal);
    vec3 earthcolor = 0.88*pow(gfFilteredEarthAtlas(earthuv), vec3(2.2));
    if (E(earthcolor) > 0.006)
    {
        vec3 incident = gfEarthIrradiance(dot(normal, sun_world));
        vec3 starlightColor = vec3(0.0);
        {
        
                const uint SKY_SAMPLES = 16u;
           for (uint i = 0u; i < SKY_SAMPLES; ++i)
        {
            vec3 sampleDir = HammersleyCosHemisphereDir(i, SKY_SAMPLES, normal);
            starlightColor += skybackground(sampleDir, vec2(0.0, 9.0), 1.0, 1.0).rgb;
#ifdef AIRGLOW
            starlightColor += airglow(groundPoint, sampleDir);
#endif
        }
        starlightColor *= PI / float(SKY_SAMPLES);
    }
        return earthcolor * (incident + starlightColor) / PI;
    }
    vec3 reflectedDir = normalize(reflect(viewDir, normal));
    float mu = clamp(dot(-viewDir, normal), 0.0, 1.0);
    vec3 origin = groundPoint + normal * gfSeaEpsilon();
    // Keep high-frequency stars and Fresnel outside the scattering cache.
    vec3 background = skybackground(reflectedDir, vec2(0.0), 1, 0).rgb;
    vec3 localFogTransmittance = vec3(1.0);
#ifdef GF_READ_OCEAN_VIEW
    vec4 oceanView = gfReadOceanView(viewDir);
    vec3 scattering = oceanView.rgb;
    localFogTransmittance = vec3(oceanView.a);
#else
    vec3 unusedLow;
    vec3 scattering = gfOceanScatter(origin, reflectedDir, unusedLow);
#endif
    float fresnelOneMinus = 1.0 - mu;
    float fresnelSquared = fresnelOneMinus * fresnelOneMinus;
    float F = 0.0204 + 0.9796 * fresnelSquared * fresnelSquared * fresnelOneMinus;
    return F * (scattering + localFogTransmittance
              * onlyafterT(origin, reflectedDir) * background);
}


// ============================================================
// INDEPENDENT EARTH RENDERER: origin + direction ONLY
// Share the exterior intersection between visible and diffuse-only Earth.
// ============================================================
float gfEarthSurfaceDistance(vec3 rayOrigin, vec3 dir)
{
    vec2 hit = gfCameraRadius >= MC_ar
        ? gfSpaceRaySphere(rayOrigin, dir, MC_r)
        : intersectGround(rayOrigin, dir);
    if (hit.y < 0.0) return -1.0;

    float epsilon = max(1e-4, abs(MC_r) * 1e-7);
    float radius = length(rayOrigin - earth_core_position);
    float t = -1.0;

    // Prefer the first front-facing intersection. When underground, the
    // sphere exit is not an exterior Earth surface: keep the legacy view.
    if (radius < MC_r - epsilon)
        return -1.0;

    if (hit.x > epsilon)
        t = hit.x;
    else if (abs(radius - MC_r) <= epsilon && radius > 1e-5 &&
             dot(dir, (rayOrigin - earth_core_position) / radius) < -1e-5 &&
             hit.y > epsilon)
        t = 0.0;

    return t;
}

vec4 renderEarth(vec3 rayOrigin, vec3 viewDir)
{
    float rayLen = length(viewDir);
    if (rayLen < 1e-6) return vec4(0.0);
    vec3 dir = viewDir / rayLen;
    float t = gfEarthSurfaceDistance(rayOrigin, dir);
    if (t < 0.0) return vec4(0.0);
    vec3 surfacePoint = rayOrigin + dir * t;
    return vec4(earth(surfacePoint, dir), 1.0);
}

vec3 atmosphere(
    vec3 rayOrigin,
    vec3 pixel_world,
    vec3 color,
    float depth,
    int steps,
    bool quadraticSampling, out vec3 lowAir
)
{
    lowAir = vec3(0.0);
    // This function NEVER shades the Earth and NEVER creates background stars.
    // Its 'color' input is the scene/sky/Earth color already selected by caller.
    if (steps <= 0) return color;

    vec3 rayVector = pixel_world - rayOrigin;
    float rayLength = length(rayVector);
    if (rayLength < 1e-4) return color;

    vec3 dir = rayVector / rayLength;
    bool isSky = depth >= 0.999999;

    vec2 atmosphereHit = intersectEarth(dir, rayOrigin);
    if (atmosphereHit.y <= 0.0) return color;

    float startT = max(atmosphereHit.x, 0.0);
    float endT = isSky
        ? atmosphereHit.y
        : min(atmosphereHit.y, rayLength);
    float epsilon = max(1e-4, abs(MC_r) * 1e-7);

    vec2 groundHit = intersectGround(rayOrigin, dir);
    vec3 cameraOffset = rayOrigin - earth_core_position;
    float cameraRadius = length(cameraOffset);
    bool insideEarth = cameraRadius < MC_r - epsilon;
    bool atSurface = abs(cameraRadius - MC_r) <= epsilon;

    if (insideEarth)
    {
        // Preserve the previous underground handling: only integrate outside
        // the solid globe, and do NOT synthesize skybackground here.
        if (groundHit.y <= 0.0) return color;
        startT = max(startT, groundHit.y);
    }
    else
    {
        float groundT = -1.0;
        if (groundHit.x > epsilon && groundHit.x >= startT &&
            groundHit.x < atmosphereHit.y)
            groundT = groundHit.x;
        else if (atSurface && cameraRadius > 1e-5 &&
                 dot(dir, cameraOffset / cameraRadius) < -1e-5 &&
                 groundHit.y > epsilon)
            groundT = 0.0;

        // Geometric occlusion only: stop the ray at the solid Earth.
        // Never replace the input color with sky or Earth shading.
        if (groundT >= 0.0 && groundT < endT)
            endT = groundT;
    }

    if (endT <= startT) return color;
    return Atomfog(color,
        rayOrigin + dir * startT,
        rayOrigin + dir * endT,
        steps, quadraticSampling, lowAir);
}

vec3 atmosphere(vec3 origin, vec3 target, vec3 color, float depth, int steps, bool quadratic)
{
    vec3 unused;
    return atmosphere(origin, target, color, depth, steps, quadratic, unused);
}

// Preserve the original atmosphere API and its uniform sampling behavior.
vec3 atmosphere(vec3 rayOrigin, vec3 pixel_world, vec3 color, float depth, int steps)
{
    return atmosphere(rayOrigin, pixel_world, color, depth, steps, false);
}


// 输入：i样本序号，sampleTotal总样本数，N世界空间单位法线
// 返回：世界空间入射方向wi，pdf = dot(N,wi)/PI
vec3 HammersleyCosHemisphereDir(uint i, uint sampleTotal, vec3 N)
{
    // Hammersley 2D低差异序列（bit反转，和你原始代码完全一致）
    uint bits = i;
    bits = (bits << 16u) | (bits >> 16u);
    bits = ((bits & 0x55555555u) << 1u) | ((bits & 0xAAAAAAAAu) >> 1u);
    bits = ((bits & 0x33333333u) << 2u) | ((bits & 0xCCCCCCCCu) >> 2u);
    bits = ((bits & 0x0F0F0F0Fu) << 4u) | ((bits & 0xF0F0F0F0u) >> 4u);
    bits = ((bits & 0x00FF00FFu) << 8u) | ((bits & 0xFF00FF00u) >> 8u);
    float rInv = float(bits) * 2.3283064365386963e-10;
    vec2 xi = vec2(float(i)/float(sampleTotal), rInv);

    // 余弦加权半球采样（局部切空间，局部z=法线方向）
    float u = xi.x;
    float v = xi.y;
    float phi = 2.0 * PI * u;
    float z = sqrt(v);
    float r = sqrt(max(0.0, 1.0 - v));
    vec3 localWi = vec3(r * cos(phi), r * sin(phi), z);

// 更稳定的TBN，避免cross接近0产生NaN
vec3 up = vec3(0.0,1.0,0.0);
if(abs(dot(N,up)) > 0.999) up = vec3(1,0,0);
vec3 T = normalize(cross(up, N));
vec3 B = cross(N, T);
mat3 TBN = mat3(T,B,N);


    return normalize(TBN * localWi);
}
vec3 gfTransmittedStars(vec3 origin, vec3 dir)
{
    return gfStarRadiance(dir) * onlyafterT(origin, dir);
}

vec3 subAtomfog(vec3 color,   vec3 rayOrigin,
    vec3 pixel_world,
    float depth)
{
    vec3 rm_v= normalize(pixel_world);
    vec2 eartht= intersectEarth( rm_v,rayOrigin);
    float eartht1=max(eartht.x,0);
      float eartht2=max(eartht.y,0);

      
         if(depth!=1.0)
      {
         float lp=length(pixel_world-rayOrigin);
           eartht2=min(lp, eartht2);
      }

      float rm_all_l=eartht2-eartht1;
      if(depth!=1.0)    
      {
    return color;
      }
            float rm_t=16;
float rm_dx=rm_all_l/rm_t;
      float sun_view_cos=clamp(
        dot(rm_v, sun_world),
        -1.0,
        1.0
    );
    float sun_r_phase=rayleighPhase(sun_view_cos);
    float sun_m_phase=miePhase(sun_view_cos);

    // 与 Atomfog 使用相同的月光开关。
    bool moonEnabled = (MOONLIGHT_BRIGHTNESS != 0) && sunAngle > 0.5;
    float moon_r_phase = 0.0;
    float moon_m_phase = 0.0;
    if (moonEnabled)
    {
        float moon_view_cos=clamp(
            dot(rm_v, -sun_world),
            -1.0,
            1.0
        );
        moon_r_phase=rayleighPhase(moon_view_cos);
        moon_m_phase=miePhase(moon_view_cos);
    }

    vec3 allcolor=color;
      vec3 halfStep = 0.5 * rm_v * rm_dx;
      vec3 rm_p=rayOrigin+eartht2*rm_v-halfStep;
      vec4 backsigema=getOpticalDepth( rm_p+halfStep,rm_v);

      vec4 frontsigema=vec4(0);
      for(int i=1;i<rm_t+1;i++)
{

   
          vec3 checkTp=rm_p-halfStep;
    frontsigema = getOpticalDepth(checkTp, rm_v);
    vec4 rm_p_sigema = frontsigema - backsigema;
    if (any(lessThan(rm_p_sigema, vec4(-1e-4)))) {
        rm_p_sigema = grafunSegmentTau(rm_p, rm_v, rm_dx);
    } else {
        rm_p_sigema = max(rm_p_sigema, vec4(0.0));
    }
    vec3 ocolor=allcolor;
    vec3 scatter_color=vec3(0);


   vec3 p_suncolor=light_color*onlyafterT(rm_p,sun_world);
   vec3 p_mooncolor=vec3(0.0);
   if (moonEnabled)
   {
       p_mooncolor=moon_color*onlyafterT(rm_p,-sun_world);
   }
   //
      vec3 rm_p_rT=exp(-rm_p_sigema.rgb);
  float rm_p_mT=exp(-rm_p_sigema.a);
  vec3 rm_p_T= rm_p_rT*rm_p_mT;
  ocolor*=rm_p_T;
  float m_s=0.7;

  float visble=gfAirSunVisible(rm_p, sun_world);
  float moon_visble=0.0;
  if (moonEnabled)
  {
      moon_visble=sunCanReachPoint(rm_p, -sun_world);
  }

  // 太阳大气散射
  scatter_color+=(1-rm_p_rT)*sun_r_phase*p_suncolor*visble;
    scatter_color+=m_s*(1-rm_p_mT)*sun_m_phase*p_suncolor*visble;
        vec3 highscatter_color = light_color*point_mulitscatter(rm_p,sun_world)*((1 - rm_p_rT) + m_s * (1 - rm_p_mT) );
    scatter_color+= highscatter_color;

  // 仅在 sunangle > 0.5 时累积月光散射。
  if (moonEnabled)
  {
      scatter_color+=(1-rm_p_rT)*moon_r_phase*p_mooncolor*moon_visble;
      scatter_color+=m_s*(1-rm_p_mT)*moon_m_phase*p_mooncolor*moon_visble;
            vec3 moon_highscatter_color =  moon_color *point_mulitscatter(rm_p,-sun_world)*((1 - rm_p_rT) + m_s * (1 - rm_p_mT) );
      scatter_color+=moon_highscatter_color;
  }
  //

rm_p-=rm_v*rm_dx;
  backsigema=frontsigema;
allcolor=ocolor+scatter_color;
}
if (rm_all_l > 0.0) allcolor += gfNightRay(rayOrigin + eartht1 * rm_v, rm_v, false);
return allcolor;
}

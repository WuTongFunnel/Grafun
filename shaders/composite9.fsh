#version 450 compatibility
#define GRAFUN_COMPOSITE8
#define GRAFUN_COMPOSITE9
#include "/lib/function.glsl"
#include "/lib/scene_positions.glsl"
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform vec3 previousCameraPosition;
uniform mat4 dhPreviousProjection;
in vec2 texcoord;
#ifdef Sun_Bloom
flat in vec3 gfLensSunlight, gfLensMoonTransfer;
#ifdef GF_DUAL_WATER_SHADOW
flat in vec3 gfBloomSunDirection;
#endif
#endif
flat in float gfExposureScale;
/* RENDERTARGETS: 0,10,12 */
layout(location = 0) out vec4 finalColor;
layout(location = 1) out vec4 preColor;
layout(location = 2) out vec4 sunBloomSeparate;
#include "/lib/18_post_taa_fusion.glsl"


//==================================================
#ifdef TAA
const bool colortex6Nearest = true;
// Unified homogeneous Prev-Jitter data
// colortex6 stores the 3D point sampled from the current triangle at the
// previous-jitter screen location. In a static scene its unjittered projection
// is N-Jp; the final +Jp below maps it to the previous raster pixel N.
// The saved previous-frame jitter is applied in the final historyUv after
// GBuffer has selected the 3D point at the corresponding N-Jp screen location.
// colortex6.a tags:
//   0 = background direction (cleared; reconstructed from shifted ray)
//   1 = camera-relative world-space position
//   2 = camera-locked viewmodel position
//   3 = Distant Horizons world-space position
//==================================================
bool gfGetSavedPreJitter(out vec2 preJitter)
{
    // composite7 snapshots the old (5,1) marker to (6,1), then writes the
    // current frame's jitter back to (5,1). This keeps the exact jitter used
    // to build the current frame's preJitter3D buffer available here.
    vec4 state = texelFetch(colortex14, ivec2(6, 1), 0);
    preJitter = state.rg;
    return state.a > 0.5;
}

bool gfLoadPrevJitterData(out vec4 data)
{
    ivec2 pixel = clamp(
        ivec2(gl_FragCoord.xy),
        ivec2(0),
        ivec2(viewWidth, viewHeight) - ivec2(1)
    );
    data = texelFetch(colortex6, pixel, 0);
    return true;
}

vec4 gfMakeBackgroundDirection(vec2 sampleUv, vec2 preJitter)
{
    // Select the background ray at N-Jp; final history UV adds Jp back.
    vec2 ndc = sampleUv * 2.0 - 1.0 - preJitter;
    vec4 rayH = gbufferProjectionInverse * vec4(ndc, 1.0, 1.0);
    vec3 viewRay = normalize(rayH.xyz);
    vec3 worldRay = normalize(mat3(gbufferModelViewInverse) * viewRay);
    return vec4(worldRay, 0.0);
}

bool gfProjectUnifiedPrevJitter(vec4 data, vec2 preJitter, out vec2 historyUv)
{
    float tag = data.a;
    vec4 previousView;
    mat4 previousProjection = gbufferPreviousProjection;

    if (tag < 0.5)
    {
        // Background direction: no translation, no finite depth.
        vec3 worldDirection = data.xyz;
        vec3 previousViewDirection =
            mat3(gbufferPreviousModelView) * worldDirection;
        previousView = vec4(normalize(previousViewDirection), 0.0);
    }
    else if (tag >= 1.5 && tag < 2.5)
    {
        // Camera-locked hand/viewmodel point.
        previousView = vec4(data.xyz, 1.0);
    }
    else
    {
        // Keep native and DH points relative to preserve subpixel detail.
        precise vec3 cameraDelta = cameraPosition - previousCameraPosition;
        precise vec3 previousCameraRelative = data.xyz;
        // The tangent origin moves with the camera. Preserve the stored point
        // exactly when stationary, including interpolation on coarse DH faces.
        if (any(notEqual(cameraDelta, vec3(0.0)))) {
            vec3 p = spherical_unmapping(data.xyz);
            previousCameraRelative = gfBendAt(p + cameraDelta, previousCameraPosition.y);
        }
        previousView = gbufferPreviousModelView
            * vec4(previousCameraRelative, 1.0);
        if (tag >= 2.5)
            previousProjection = dhPreviousProjection;
    }

    vec4 previousClip = previousProjection * previousView;
    if (previousClip.w <= 0.0)
        return false;

    vec2 previousNdc = previousClip.xy / previousClip.w;
    // Bounds are tested after adding Jp below. N-Jp can lie just outside the
    // unjittered viewport while the final jittered history pixel N is valid.

    // Mandatory final compensation: history color is stored at the previous
    // frame's jittered raster position. Projection matrices are unjittered.
    historyUv = (previousNdc + preJitter) * 0.5 + 0.5;

    return true;
}

//==============================
// YCoCg neighborhood clamp
//==============================
//==============================
// YCoCg
//==============================
vec3 RGBToYCoCg(vec3 c)
{
    return vec3(
        0.25 * c.r +
        0.5  * c.g +
        0.25 * c.b,
        0.5 * c.r -
        0.5 * c.b,
        -0.25 * c.r +
        0.5  * c.g -
        0.25 * c.b
    );
}
vec3 YCoCgToRGB(vec3 c)
{
    float Y  = c.x;
    float Co = c.y;
    float Cg = c.z;
    return vec3(
        Y + Co - Cg,
        Y + Cg,
        Y - Co - Cg
    );
}
vec3 ycocgAABBClampToCenter9(vec2 texcoord, vec3 historyColor)
{
    vec3 cMin = vec3(1e10);
    vec3 cMax = vec3(-1e10);
    ivec2 ipos = ivec2(texcoord * vec2(viewWidth, viewHeight));
    ivec2 res = ivec2(viewWidth, viewHeight);
    for(int x = -1; x <= 1; x++)
    {
        for(int y = -1; y <= 1; y++)
        {
            ivec2 pos = ipos + ivec2(x,y);
            pos = clamp(pos, ivec2(0), res - ivec2(1));
            vec3 rgb = texelFetch(colortex0, pos, 0).rgb;
            vec3 yc = RGBToYCoCg(rgb);
            cMin = min(cMin, yc);
            cMax = max(cMax, yc);
        }
    }
    vec3 pYc = RGBToYCoCg(historyColor);
    vec3 clampedYc = clamp(pYc, cMin, cMax);
    return YCoCgToRGB(clampedYc);
}
//==============================
// Depth
//==============================
float LinearizeDepth(float d)
{
    float z =
        d * 2.0 - 1.0;
    return
        2.0 *
        gbufferProjection[3][2]
        /
        (
        gbufferProjection[2][3] * z
        -
        gbufferProjection[3][3]
        );
}
// Fold the two central Catmull-Rom taps on each axis into one linear fetch.
vec3 gfHistoryCatmullRom9(vec2 uv)
{
    vec2 size = vec2(textureSize(colortex10, 0));
    vec2 p = uv * size - 0.5;
    vec2 base = floor(p) + 0.5;
    vec2 f = fract(p);
    vec2 w0 = -0.5 * f * (1.0 - f) * (1.0 - f);
    vec2 w3 = -0.5 * f * f * (1.0 - f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w12 = 1.0 - w0 - w3;
    vec2 weights[3] = vec2[3](w0, w12, w3);
    vec2 taps[3] = vec2[3](base - 1.0, base + w2 / w12, base + 2.0);
    for (int i = 0; i < 3; ++i)
        taps[i] = clamp(taps[i], vec2(0.5), size - 0.5) / size;

    vec3 result = vec3(0.0);
    for (int y = 0; y < 3; ++y)
        for (int x = 0; x < 3; ++x)
            result += textureLod(colortex10, vec2(taps[x].x, taps[y].y), 0.0).rgb
                    * (weights[x].x * weights[y].y);
    return result;
}

vec3 taa(vec3 Color)
{
    vec2 preJitter;
    if (!gfGetSavedPreJitter(preJitter))
        return Color;

    vec4 prevJitterData;
    if (!gfLoadPrevJitterData(prevJitterData))
        return Color;

    // Alpha=0 is the cleared background marker. Reconstruct its ray at N-Jp;
    // the shared final +Jp compensation below maps it to the history pixel N.
    if (prevJitterData.a < 0.5)
        prevJitterData = gfMakeBackgroundDirection(texcoord, preJitter);

    vec2 historyUv;
    if (!gfProjectUnifiedPrevJitter(prevJitterData, preJitter, historyUv))
        return Color;

    // Debug: mark reprojection errors below 0.01 pixels on both axes.
    // Compare in pixel units, not normalized UV units.
    vec2 uvDiffPixels = abs(historyUv - texcoord)
        * vec2(viewWidth, viewHeight);
    if (all(lessThan(uvDiffPixels, vec2(0.01))))
    {
 
        historyUv = texcoord;
    }

    // Validate after snapping so a tiny edge discrepancy can still snap to
    // the valid current texcoord instead of being rejected prematurely.
    if (any(lessThan(historyUv, vec2(0.0))) ||
        any(greaterThanEqual(historyUv, vec2(1.0))))
        return Color;

    vec3 historyColor = gfHistoryCatmullRom9(historyUv);
    historyColor = ycocgAABBClampToCenter9(texcoord, historyColor);

    return mix(historyColor, Color, 0.03);
}

#endif // TAA
float LinearToWindowDepth(float linDepth)
{
    float A = gbufferProjection[2][2];
    float B = gbufferProjection[3][2];
    linDepth = max(linDepth, 1e-6);
    float zNdc = B / linDepth - A;
    return zNdc * 0.5 + 0.5;
}
void main()
{
    vec3 fColor = texture(colortex0, texcoord).xyz;
#ifdef TAA
    vec3 taaResult = taa(fColor);
    finalColor = vec4(taaResult, 1.0);
    preColor.rgb = taaResult;
    preColor.a = texture(depthtex0, texcoord).r;
#else
    finalColor = vec4(fColor, 1.0);
    preColor = vec4(0.0);
#endif
    // Exposure / Sun+Moon halo / Vignette.
    gfApplyComposite10FromTaa(finalColor);
}

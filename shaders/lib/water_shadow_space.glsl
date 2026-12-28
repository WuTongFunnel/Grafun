#ifndef GRAFUN_WATER_SHADOW_SPACE_GLSL
#define GRAFUN_WATER_SHADOW_SPACE_GLSL

// Iris selects the active shadow caster: sun during daytime, moon at night.
// This is the same celestial position used to build shadowModelView.
// Uniform inputs only. All surface and fog queries share this direction.
vec3 gfActiveShadowLight = normalize(mat3(gbufferModelViewInverse) * normalize(shadowLightPosition));
vec3 gfWaterActiveLightDirection()
{
    return gfActiveShadowLight;
}

// Air and water use the same render-distance half-width and radial XY warp.
// World positions are camera-relative after Grafun's spherical mapping.
const float gfWaterShadowPixels = float(shadowMapResolution);

vec3 gfWaterSunDirection(vec3 sun)
{
    // Directions point back toward the sun. Snell takes the incident beam.
    if (sun.y <= 0.0) return sun;
    return -refract(-normalize(sun), vec3(0,1,0), 1.0 / GF_WATER_IOR);
}

// Reverse the same flat interface for the apparent solar disc. A missing
// exit (downward view or total internal reflection) cannot see the sun.
vec3 gfFlatWaterAirRay(vec3 waterDir)
{
    if (waterDir.y <= 0.0) return vec3(0.0);
    return refract(waterDir, vec3(0,-1,0), GF_WATER_IOR);
}

mat3 gfWaterShadowFrame(vec3 sun)
{
    // Rotate the horizontal basis to the flat-interface refracted direction.
    // This form stays well-defined when the sun passes the zenith.
    vec3 l = gfWaterSunDirection(sun);
    vec2 a = l.xz / (1.0 + l.y);
    vec3 u = vec3(1.0 - a.x*l.x, -l.x, -a.x*l.z);
    vec3 v = vec3(a.y*l.x, l.z, a.y*l.z - 1.0);
    return mat3(u, v, l);
}

// Symmetric orthographic Z bounds in blocks. Leave room for tall terrain
// even on short shadow distances, without compressing Z into a tiny band.
#define gfWaterZExtent (max(512.0, 2.0 * far))

float gfWaterClipZ(mat3 frame, vec3 p)
{
    return -dot(p, frame[2]) / gfWaterZExtent;
}

// Recover the relative height between two points in this projection.
// XY is in undistorted, snapped clip coordinates; Z is window depth.
float gfWaterHeightDelta(vec3 light, vec2 dPlane, float dDepth)
{
    return dot(dPlane, vec2(-light.x, light.z)) * far
         - dDepth * (2.0 * gfWaterZExtent) * light.y;
}

vec2 gfWaterShadowPlaneAt(mat3 frame, vec3 p, vec3 camera)
{
    // Snap the light-space origin before warping, using the central texel pitch.
    float pitch = (2.0 * far / gfWaterShadowPixels) * (1.0 - gfShadowWarp);
    vec2 center = (mod(camera, 256.0) * frame).xy / pitch;
    vec2 offset = (fract(center + 0.5) - 0.5) * pitch;
    return ((p * frame).xy + offset) / far;
}

vec2 gfWaterShadowPlane(mat3 frame, vec3 p)
{
    return gfWaterShadowPlaneAt(frame, p, cameraPosition);
}

vec2 gfWaterShadowPixel(vec2 plane)
{
    return (gfDistortShadowXY(plane) * 0.5 + 0.5) * gfWaterShadowPixels;
}

// Analytic inverse of gfDistortShadowXY. Pixel centers in the unreachable
// corners of the warped map have no finite light-space position.
bool gfWaterTexelPlane(ivec2 pixel, out vec2 plane)
{
    vec2 xy = (vec2(pixel) + 0.5) * (2.0 / gfWaterShadowPixels) - 1.0;
    float denom = 1.0 - gfShadowWarp * length(xy);
    if (denom <= 0.0) return false;
    plane = xy * ((1.0 - gfShadowWarp) / denom);
    return true;
}

#endif // GRAFUN_WATER_SHADOW_SPACE_GLSL

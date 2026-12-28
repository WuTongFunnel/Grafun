vec2 gfStarUV(vec3 dir)
{
    float longitude = dot(dir.xz, dir.xz) > 0.0 ? atan(dir.z, dir.x) : 0.0;
    return vec2(longitude / (2.0 * PI) + 0.5, acos(clamp(-dir.y, -1.0, 1.0)) / PI);
}

// The PNG stores custom Log8 data in a non-sRGB texture.
vec3 gfDecodeMilkyWayLog8(vec3 code)
{
    return (exp2(14.0 * code) - vec3(1.0)) / 16383.0;
}

// Bilinear in linear light, not in log code space. ERP repeats in longitude
// and clamps at the poles. Texel-center alignment matches normalized texture UVs.
vec3 gfSampleMilkyWayLog8(sampler2D map, vec2 uv)
{
    ivec2 size = textureSize(map, 0);
    vec2 p = vec2(fract(uv.x), clamp(uv.y, 0.0, 1.0)) * vec2(size) - vec2(0.5);
    ivec2 lo = ivec2(floor(p));
    vec2 f = fract(p);
    int x0 = lo.x < 0 ? size.x - 1 : lo.x;
    int x1 = x0 == size.x - 1 ? 0 : x0 + 1;
    int y0 = clamp(lo.y,     0, size.y - 1);
    int y1 = clamp(lo.y + 1, 0, size.y - 1);
    vec3 c00 = gfDecodeMilkyWayLog8(texelFetch(map, ivec2(x0, y0), 0).rgb);
    vec3 c10 = gfDecodeMilkyWayLog8(texelFetch(map, ivec2(x1, y0), 0).rgb);
    vec3 c01 = gfDecodeMilkyWayLog8(texelFetch(map, ivec2(x0, y1), 0).rgb);
    vec3 c11 = gfDecodeMilkyWayLog8(texelFetch(map, ivec2(x1, y1), 0).rgb);
    return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
}

// Fitted Galactic pole in the star texture's rotated ERP frame:
// longitude = 2*pi*(u-0.5), latitude = pi*(v-0.5). Length folds in 1/sigma.
const vec3 gfMilkyWayScaledGalacticPole = vec3(2.778018762145502, 1.381006083699954, -0.7169114101424624);

float gfMilkyWayLatitudeGain(vec3 dir)
{
    float q = dot(dir, gfMilkyWayScaledGalacticPole);
    return 1.329385919534948 - 0.568560420762503 * exp(-q * q);
}

vec3 gfSampleCalibratedMilkyWay(sampler2D map, vec3 worldDirection, float meanY)
{
    // worldDirection is unit length at every caller.
    vec3 dir = gfStarRotation * worldDirection;
    vec3 linearRGB = gfSampleMilkyWayLog8(map, gfStarUV(dir));
    return linearRGB * (gfMilkyWayLatitudeGain(dir) * gfMilkyWayRadianceScale(meanY));
}

// Diffuse star map only. The caller supplies visibility and path transmission.
vec3 gfStarRadiance(vec3 direction)
{
    return gfSampleCalibratedMilkyWay(starmaplight, direction, gfMilkyWayLightMeanY);
}

// Vacuum background: no Rayleigh, Mie, LUT or atmospheric refraction.
vec4 gfSkyBackgroundDisc(vec3 pixel_world, vec2 texcoord, float depth, float r, bool showSun)
{


    // pixel_world is unit length at every caller.
    if (r > 0.0) return vec4(gfStarRadiance(pixel_world), 1.0);
    vec4 color = vec4(0.0, 0.0, 0.0, 1.0);
    if (depth ==1.0)
    {
        color.rgb = gfSampleCalibratedMilkyWay(starmap, pixel_world, gfMilkyWayVisualMeanY);
        if (showSun) color.rgb = sun_see_color * (float(SUN_DISC_BRIGHTNESS) / 100.0);
        color.rgb = moon(pixel_world, color.rgb);
    }
    return color;
}

bool gfInsideSunDisc(vec3 dir)
{
    return dot(sun_world, dir) > cos(radians(0.25));
}

vec4 skybackground(vec3 pixel_world, vec2 texcoord, float depth, float r)
{
    return gfSkyBackgroundDisc(pixel_world, texcoord, depth, r, gfInsideSunDisc(pixel_world));
}

vec4 sky(vec2 texcoord, float depth, float r)
{
    vec3 direction = screenxyz_to_worldxyz(vec4(texcoord, depth, 1.0));
    return skybackground(direction, texcoord, depth, 0.0);
}

vec4 reflect_sky(vec3 direction, float r)
{
    return skybackground(direction, vec2(0.0), 1.0, 0.0);
}

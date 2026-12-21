vec2 gfStarUV(vec3 direction)
{
    vec3 dir = gfStarRotation * normalize(direction);
    float longitude = dot(dir.xz, dir.xz) > 0.0 ? atan(dir.z, dir.x) : 0.0;
    return vec2(longitude / (2.0 * PI) + 0.5, acos(clamp(-dir.y, -1.0, 1.0)) / PI);
}

// Diffuse star map only. The caller supplies visibility and path transmission.
vec3 gfStarRadiance(vec3 direction)
{
    return textureLod(starmaplight, gfStarUV(direction), 0.0).rgb
         * (gfNightReferenceRadiance() * 7.72e-11);
}

// Vacuum background: no Rayleigh, Mie, LUT or atmospheric refraction.
vec4 gfSkyBackgroundDisc(vec3 pixel_world, vec2 texcoord, float depth, float r, bool showSun)
{


    if (r > 0.0) return vec4(gfStarRadiance(pixel_world), 1.0);
    vec2 uv = gfStarUV(pixel_world);
    vec4 color = vec4(0.0, 0.0, 0.0, 1.0);
          vec4 stark = vec4(gfNightReferenceRadiance()) * (7.72e-11);
    if (depth ==1.0)
    {
        color.rgb =stark.rgb * texture(starmap, uv).rgb;
        if (showSun) color.rgb = sun_see_color * (float(SUN_DISC_BRIGHTNESS) / 100.0);
        color.rgb = moon(normalize(pixel_world), color.rgb);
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

#version 430
#include "/lib/00_globals.glsl"
layout(local_size_x = 1, local_size_y = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
#ifdef GF_DUAL_WATER_SHADOW
// water_shadow_space uses gfShadowWarp and gfDistortShadowXY from 01_shadows.
#include "/lib/01_shadows.glsl"
#include "/lib/water_shadow_space.glsl"
#include "/lib/water_shadow_layers.glsl"

// After the shadow draw, tag this surface for the next frame. Do not
// derive the old light direction from the current time or camera rotation.
void main()
{
    vec3 activeLight = gfWaterActiveLightDirection();
    for (int i = 0; i < 3; ++i) {
        imageStore(gfWaterLayers, gfWaterHeader + ivec2(i+1, 0), uvec4(floatBitsToUint(activeLight[i])));
        imageStore(gfWaterLayers, gfWaterHeader + ivec2(i+4, 0), uvec4(floatBitsToUint(cameraPosition[i])));
    }
    imageStore(gfWaterLayers, gfWaterHeader, uvec4(activeLight.y > 0.0 ? gfWaterFrameTag(frameCounter) : 0u));
}
#else
void main() {}
#endif

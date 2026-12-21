#version 450 compatibility
#include "/lib/function.glsl"
#include "/lib/scene_positions.glsl"
#include "/lib/16_ground_fog.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_fog.glsl"
#endif

in vec2 texcoord;
/* RENDERTARGETS: 0,7 */
layout(location = 0) out vec4 finalcolor;
layout(location = 1) out vec4 Lcolor;
void main() {
vec4 currentScene = texture(colortex0, texcoord);
#if defined(GF_SEPARATE_REFLECTION_FOG)
    // Restore the direct camera path before exposure and material compositing.
    if (isEyeInWater == 1 && currentScene.a > 1.5) {
        vec3 receiver = texelFetch(colortex15, ivec2(gl_FragCoord.xy), 0).xyz;
        currentScene = vec4(gfWaterFog(currentScene.rgb, vec3(0.0), receiver, false), 1.0);
    }
#endif
vec3 hdr = max(currentScene.rgb, vec3(0.0));

float luminance = (E(hdr));
 if(luminance<1e-10) luminance=1e-10;
Lcolor = vec4(log2(luminance), 0.0, 0.0, 1.0);

    vec4 materialFlags = texture(colortex8, texcoord);
    float alpha_g=materialFlags.g;
     finalcolor = currentScene;
            			#ifdef DISTANT_HORIZONS
if(gfDhFrontSky(texcoord))
#else
if(texture(depthtex0, texcoord).r==1.0)
#endif
	{
		return;
	}
          float alpha_t=materialFlags.r;
          bool isWater = materialFlags.b > 0.5;
          if (isWater)
          {
#if GF_WATER_RENDER_TYPE == 0
              // Reflection is already premultiplied by the Fresnel coefficient
              // in composite5. The water has NO diffuse term.
              vec3 transmission = currentScene.rgb;
#ifdef DEBUG_HIDE_UNDERWATER
              if (isEyeInWater == 0) transmission = vec3(0.0);
#endif
#ifdef GRAFUN_REFLECTIONS
              vec4 reflectResult = texture(colortex12, texcoord);
#ifdef DEBUG_HIDE_WATER_REFLECTION
              reflectResult.rgb = vec3(0.0); // Preserve Fresnel in alpha.
#endif
#else
              vec4 reflectResult = vec4(0.0);
#endif
              float F = clamp(reflectResult.a, 0.0, 1.0);
              finalcolor.rgb = transmission * (1.0 - F) + reflectResult.rgb;
              if (isEyeInWater == 1) {
                  vec3 surface = gfFrontPosition(ivec2(gl_FragCoord.xy));
#ifdef Sun_Bloom
                  // The lens reads only the visible disc's interface transmission.
                  // Its RGB source is light_color, separate from reflected and fog light.
                  if (currentScene.a < -0.5) finalcolor.a = -(1.0 - F);
#endif
                  finalcolor.rgb = gfWaterFog(finalcolor.rgb, vec3(0.0), surface, true);
              }
              else {
                  // Only a real translucent foreground needs this segment.
                  // Opaque pixels have already received air fog in composite4.
                  ivec2 px = ivec2(gl_FragCoord.xy);
                  vec4 surface = texelFetch(colortex4, px, 0);
                  if (surface.a > 0.0) {
                      float skyLight = texelFetch(colortex1, px, 0).g;
                      finalcolor.rgb = groundFog(finalcolor.rgb, vec3(0.0),
                                                 surface.xyz, skyLight * skyLight);
                  }
              }
              // Update exposure statistics for the actual water result.
              float waterL = max(E(max(finalcolor.rgb, vec3(0.0))), 1e-10);
              Lcolor = vec4(log2(waterL), 0.0, 0.0, 1.0);
#endif
              return;
          }
#ifndef GRAFUN_REFLECTIONS
          return;
#endif
          if (alpha_g > 0.5) {
        return;
    }
      if (!isWater && alpha_t < 0.001&&wetness<0.01) {
        return;
    }
 float dx = gfPixelSize.x;
float dy = gfPixelSize.y;
float range = REFLECTION_BLUR;   // 采样半径，单位：像素

vec4 testcolor = vec4(0.0);
float count = 0.0;

// y轴范围，围绕当前texcoord.y
float yMin = max(texcoord.y - range * dy, 0.0);
float yMax = min(texcoord.y + range * dy, 1.0);

// x轴范围，围绕当前texcoord.x
float xMin = max(texcoord.x - range * dx, 0.0);
float xMax = min(texcoord.x + range * dx, 1.0);

for(float i = yMin; i <= yMax; i += dy)
{
    for(float j = xMin; j <= xMax; j += dx)
    {
        // All water pixels already returned above. The old predicate
        // (!isWater || neighborIsWater) was always true in this loop.
        testcolor += texture(colortex12, vec2(j, i));
        count += 1.0;
    }
}
vec4 avgColor = testcolor / max(count, 1.0);
vec3 reflect_color=avgColor.rgb;
 if (alpha_t < 0.001&&wetness>0.01) {
    finalcolor.rgb+=wetness*reflect_color;
        return;
    }
finalcolor.rgb+=reflect_color;

}

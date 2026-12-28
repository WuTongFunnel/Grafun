#version 450 compatibility
#define GF_FULLSCREEN_JITTER 1
#include "/lib/function.glsl"
#include "/lib/scene_positions.glsl"
#include "/lib/16_ground_fog.glsl"
#if GF_WATER_RENDER_TYPE == 0
#include "/lib/water_fog.glsl"
#include "/lib/water_fog_cache.glsl"
#define GF_SHELL_UNDERWATER_ONLY
#include "/lib/water_shell.glsl"

// A true distant-sky neighbor is missing geometry, not an opaque bank.
bool gfUnderwaterShellSkyPixel(ivec2 p, ivec2 size)
{
    if (any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, size)))
        return false;
    if (texelFetch(depthtex0, p, 0).r < 1.0) return false;
#ifdef DISTANT_HORIZONS
    return texelFetch(dhDepthTex0, p, 0).r >= 1.0;
#else
    return true;
#endif
}

// Crossfade only along the missing-geometry edge of a real water mesh.
// Do not blur or sample neighbouring colors: both radiance solutions are
// evaluated at this pixel's own view ray. At an adjacent sky pixel the
// interface solution is exactly the same as the virtual-shell solution.
float gfUnderwaterShellEdgeBlend(ivec2 p)
{
    ivec2 size = textureSize(depthtex0, 0);
    int radius = clamp(int(16.0 * viewHeight / 1080.0 + 0.5), 8, 64);
    int nearest = radius;
    const ivec2 axes[4] = ivec2[4](ivec2(1,0), ivec2(-1,0),
                                  ivec2(0,1), ivec2(0,-1));
    for (int i = 0; i < 4; ++i) {
        ivec2 axis = axes[i];
        if (gfUnderwaterShellSkyPixel(p + axis, size)) return 1.0;
        if (!gfUnderwaterShellSkyPixel(p + axis * nearest, size)) continue;
        int lo = 1, hi = nearest;
        for (int j = 0; j < 6; ++j) {
            if (hi - lo <= 1) break;
            int mid = (lo + hi) / 2;
            if (gfUnderwaterShellSkyPixel(p + axis * mid, size)) hi = mid;
            else lo = mid;
        }
        nearest = min(nearest, hi);
    }
    return 1.0 - smoothstep(1.0, float(radius), float(nearest));
}
#endif

in vec2 texcoord;
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
/* RENDERTARGETS: 0,9,7 */
#else
/* RENDERTARGETS: 0,9 */
#endif
layout(location = 0) out vec4 finalcolor;
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
layout(location = 2) out vec4 Lcolor;
#endif
void gfSceneColorMain() {
ivec2 pixel = ivec2(gl_FragCoord.xy);
vec4 currentScene = vec4(gfSceneHdrFetch(colortex0, pixel, 0).rgb, texelFetch(colortex9, pixel, 0).r);
#if defined(GF_SEPARATE_REFLECTION_FOG)
    // Restore the direct camera path before exposure and material compositing.
    if (isEyeInWater == 1 && currentScene.a > 1.5) {
        vec3 receiver = texelFetch(colortex15, pixel, 0).xyz;
#ifdef GF_HALF_RES_WATER_FOG
        vec3 waterFogTransmittance, waterFogScatter;
        if (gfReadHalfResolutionWaterFog(pixel, false, receiver,
                                         waterFogTransmittance, waterFogScatter))
            currentScene = vec4(currentScene.rgb * waterFogTransmittance
                              + waterFogScatter, 1.0);
        else
#endif
        currentScene = vec4(gfWaterFog(currentScene.rgb, vec3(0.0), receiver, false), 1.0);
    }
#endif
    finalcolor = currentScene;
#ifdef DISTANT_HORIZONS
    bool sky = gfDhFrontSky(texcoord);
#else
    bool sky = texelFetch(depthtex0, pixel, 0).r == 1.0;
#endif
    vec4 materialFlags = texelFetch(colortex8, pixel, 0);
    bool isWater = materialFlags.b > 0.5;
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
#if GF_WATER_RENDER_TYPE == 0
    // Water writes its own post-composite luminance below.
    if (sky || !isWater)
#endif
    {
        float luminance = E(max(currentScene.rgb, vec3(0.0)));
        if (luminance < 1e-10) luminance = 1e-10;
        Lcolor = vec4(log2(luminance), 0.0, 0.0, 1.0);
    }
#endif
#if GF_WATER_RENDER_TYPE == 0 && defined(DEBUG_WATER_SHELL_PATH)
    // Visualize the selected real-water transport path before air fog or
    // reflection. The sky / virtual ocean pass and its LUT are not modified.
    if (isEyeInWater == 0 && isWater) {
        vec3 marker = sky ? vec3(1.0, 0.08, 0.02)
                    : currentScene.a > 2.5 ? vec3(0.02, 1.0, 0.02)
                    : vec3(0.02, 0.15, 1.0);
        finalcolor = vec4(marker, 1.0);
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
        float markerL = max(E(max(currentScene.rgb, vec3(0.0))), 1e-10);
        Lcolor = vec4(log2(markerL), 0.0, 0.0, 1.0);
#endif
        return;
    }
#endif
    if (sky) return;
    if (gfIsIceMaterial(materialFlags)) {
        vec4 reflection = vec4(0.0);
#ifdef GRAFUN_REFLECTIONS
        reflection = gfHdrFetch(colortex12, pixel, 0);
#endif
        finalcolor.rgb = currentScene.rgb + reflection.rgb;
        vec3 surface = gfFrontPosition(pixel);
#if GF_WATER_RENDER_TYPE == 0
        if (isEyeInWater == 1) {
            finalcolor.rgb = gfWaterFog(finalcolor.rgb, vec3(0.0), surface, false);
        } else
#endif
        {
            bool rearSky = texelFetch(depthtex1, pixel, 0).r >= 1.0;
#ifdef DISTANT_HORIZONS
            rearSky = rearSky && texelFetch(dhDepthTex1, pixel, 0).r >= 1.0;
#endif
            float skyLight = rearSky ? 1.0 : texelFetch(colortex1, pixel, 0).g;
            finalcolor.rgb = groundFog(finalcolor.rgb, vec3(0.0), surface, skyLight * skyLight);
        }
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
        Lcolor = vec4(log2(max(E(max(finalcolor.rgb, vec3(0.0))), 1e-10)), 0.0, 0.0, 1.0);
#endif
        return;
    }
    float alpha_g = materialFlags.g;
    float alpha_t = materialFlags.r;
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
              vec4 reflectResult = gfHdrFetch(colortex12, pixel, 0);
#ifdef DEBUG_HIDE_WATER_REFLECTION
              reflectResult.rgb = vec3(0.0); // Preserve Fresnel in alpha.
#endif
#else
              vec4 reflectResult = vec4(0.0);
#endif
              float F = clamp(reflectResult.a, 0.0, 1.0);
              finalcolor.rgb = transmission * (1.0 - F) + reflectResult.rgb;
              if (isEyeInWater == 1) {
                  vec3 surface = gfFrontPosition(pixel);
#ifdef Sun_Bloom
                  // The lens reads only the visible disc's interface transmission.
                  // Its RGB source is light_color, separate from reflected and fog light.
                  if (currentScene.a < -0.5) finalcolor.a = -(1.0 - F);
#endif
#ifdef GF_HALF_RES_WATER_FOG
                  vec3 waterFogTransmittance, waterFogScatter;
                  if (gfReadHalfResolutionWaterFog(pixel, true, surface,
                                                   waterFogTransmittance, waterFogScatter))
                      finalcolor.rgb = finalcolor.rgb * waterFogTransmittance + waterFogScatter;
                  else
#endif
                  finalcolor.rgb = gfWaterFog(finalcolor.rgb, vec3(0.0), surface, true);

                  // The real water LOD ends abruptly, but the synthetic
                  // water shell continues. Match the complete underwater
                  // radiance at the boundary, after camera-path attenuation.
                  // Only the distant horizontal sea mesh can continue into
                  // the virtual ocean shell. Never crossfade a water wall.
                  vec3 baseNormal = normalize(texelFetch(colortex5, pixel, 0).rgb * 2.0 - 1.0);
                  if (texelFetch(colortex4, pixel, 0).a > 0.0 &&
                      abs(dot(baseNormal, gfLocalUp(surface))) > 0.85) {
                      float shellBlend = gfUnderwaterShellEdgeBlend(pixel);
                      if (shellBlend > 0.0) {
                          vec3 direction = normalize(screenxyz_to_worldxyz(vec4(texcoord, 1.0, 1.0)));
                          vec3 shellColor = gfShellUnderwaterMiss(direction);
                          finalcolor.rgb = mix(finalcolor.rgb, shellColor, shellBlend);
#ifdef Sun_Bloom
                          if (finalcolor.a < 0.0)
                              finalcolor.a = shellBlend >= 0.999 ? 1.0 : finalcolor.a * (1.0 - shellBlend);
#endif
                      }
                  }
              }
              else {
                  // Only a real translucent foreground needs this segment.
                  // Opaque pixels have already received air fog in composite4.
                  vec4 surface = texelFetch(colortex4, pixel, 0);
                  if (surface.a > 0.0) {
                      // The opaque lightmap buffer is persistent and sky
                      // fragments do not write it. Never read its stale
                      // value when the water is in front of native/DH sky.
                      bool rearSky = texelFetch(depthtex1, pixel, 0).r >= 1.0;
#ifdef DISTANT_HORIZONS
                      rearSky = rearSky && texelFetch(dhDepthTex1, pixel, 0).r >= 1.0;
#endif
                      float skyLight = rearSky ? 1.0 : texelFetch(colortex1, pixel, 0).g;
                      finalcolor.rgb = groundFog(finalcolor.rgb, vec3(0.0),
                                                 surface.xyz, skyLight * skyLight);
                  }
              }
#ifdef GRAFUN_CAMERA_AUTO_EXPOSURE
              // Update exposure statistics for the actual water result.
              float waterL = max(E(max(finalcolor.rgb, vec3(0.0))), 1e-10);
              Lcolor = vec4(log2(waterL), 0.0, 0.0, 1.0);
#endif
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
 vec4 avgColor;
// Keep the exact box-filter result for every supported radius. The default
// paths use fixed texel fetches so the shader does not execute a variable
// floating-point loop (or a sampler read at a pixel-center UV) per pixel.
if (REFLECTION_BLUR == 0.0)
{
    // texcoord is the center of the current pixel. At radius zero the original
    // loop samples that single texel, so a direct fetch is equivalent.
    avgColor = gfHdrFetch(colortex12, pixel, 0);
}
else if (REFLECTION_BLUR == 1.0)
{
// The default radius is exactly one pixel. Use a statically bounded 3x3
// texelFetch kernel instead of two floating-point loops and normalized UV
// sampling. At pixel centers this is equivalent to textureLod(..., 0.0).
 ivec2 blurSize = ivec2(viewWidth, viewHeight);
if (all(greaterThanEqual(pixel, ivec2(1))) &&
    all(lessThan(pixel, blurSize - ivec2(1))))
{
    // Interior pixels sample exact texel centers in a fixed 3x3 footprint.
    vec4 blurSum = vec4(0.0);
    for (int y = -1; y <= 1; ++y)
    {
        for (int x = -1; x <= 1; ++x)
            blurSum += gfHdrFetch(colortex12, pixel + ivec2(x, y), 0);
    }
    avgColor = blurSum * (1.0 / 9.0);
}
else
{
    // Keep the original clamped-UV behavior at the image boundary. Its
    // half-texel samples are not identical to clamped texelFetch taps.
    float dx = gfPixelSize.x;
    float dy = gfPixelSize.y;
    float yMin = max(texcoord.y - dy, 0.0);
    float yMax = min(texcoord.y + dy, 1.0);
    float xMin = max(texcoord.x - dx, 0.0);
    float xMax = min(texcoord.x + dx, 1.0);
    vec4 edgeSum = vec4(0.0);
    float edgeCount = 0.0;
    for (float sy = yMin; sy <= yMax; sy += dy)
        for (float sx = xMin; sx <= xMax; sx += dx)
        {
            edgeSum += gfHdrSample(colortex12, vec2(sx, sy), 0.0);
            edgeCount += 1.0;
        }
    avgColor = edgeSum / max(edgeCount, 1.0);
}
}
else
{
float dx = gfPixelSize.x;
float dy = gfPixelSize.y;
float range = REFLECTION_BLUR;   // 采样半径，单位：像素
vec4 testcolor = vec4(0.0);
float count = 0.0;
float yMin = max(texcoord.y - range * dy, 0.0);
float yMax = min(texcoord.y + range * dy, 1.0);
float xMin = max(texcoord.x - range * dx, 0.0);
float xMax = min(texcoord.x + range * dx, 1.0);
for(float i = yMin; i <= yMax; i += dy)
{
    for(float j = xMin; j <= xMax; j += dx)
    {
        testcolor += gfHdrSample(colortex12, vec2(j, i), 0.0);
        count += 1.0;
    }
}
avgColor = testcolor / max(count, 1.0);
}
vec3 reflect_color=avgColor.rgb;
 if (alpha_t < 0.001&&wetness>0.01) {
    finalcolor.rgb+=wetness*reflect_color;
        return;
    }
finalcolor.rgb+=reflect_color;

}

// Separate signed alpha from packed HDR RGB.
layout(location = 1) out vec4 gfSceneAlphaOut;
void main() {
    gfSceneColorMain();
    finalcolor.rgb = gfSceneHdrEncode(finalcolor.rgb);
    gfSceneAlphaOut = vec4(finalcolor.a, 0.0, 0.0, finalcolor.a);
}

#ifndef GF_SCENE_LAYERS_GLSL
#define GF_SCENE_LAYERS_GLSL

// Resolve native and DH ownership once per pixel. Keep each depth paired
// with its own projection, even when DH water covers native terrain.
struct GfSceneLayers {
    float front;
    float rear;
    bool dhFront;
    bool dhRear;
    bool translucent;
};

GfSceneLayers gfSceneLayers(ivec2 pixel, vec2 uv)
{
    float a = texelFetch(depthtex0, pixel, 0).r;
    float b = texelFetch(depthtex1, pixel, 0).r;
    GfSceneLayers s = GfSceneLayers(a, b, false, false, a != b);
#ifdef DISTANT_HORIZONS
    if (s.translucent && b < 1.0) return s;
    float da = a == b ? textureLod(dhDepthTex0, uv, 0.0).r : 1.0;
    if (b < 1.0 && da == 1.0) return s;
    float db = textureLod(dhDepthTex1, uv, 0.0).r;
    if (b == 1.0 && db < 1.0) {
        s.rear = db;
        s.dhRear = true;
    }
    if (a == b && da < 1.0 &&
        (a == 1.0 || (da != db && gfDhViewZ(uv, da) > gfNativeViewZ(uv, a)))) {
        s.front = da;
        s.dhFront = true;
        s.translucent = da != db;
    }
#endif
    return s;
}
#endif

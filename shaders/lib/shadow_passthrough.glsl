// Iris exposes driver extensions as MC_GL_* before preprocessing.
// A second water projection requires explicit triangle emission.
#include "/lib/shadow_nv_support.glsl"
#if defined(GF_NV_SHADOW_SUPPORTED) && !defined(GF_DUAL_WATER_SHADOW)
    #define GF_USE_NV_SHADOW_PASS
#define GF_CASTER_FIELDS vec2 uv; vec4 tint; flat float water; vec2 worldXZ;
#endif

#ifndef GF_NV_SHADOW_SUPPORT_CHECKED
#define GF_NV_SHADOW_SUPPORT_CHECKED
// Iris 1.7.2 + Sodium 0.5.8 on MC 1.20.4 links the chunk GS as a
// conventional shader. Guard both the extension and the stage interfaces.
// Iris 1.12.5 Vulkan: passthrough can leave the shadow map empty.
// Keep explicit EmitVertex for Vulkan even when the NV macro is present.
#if !defined(IRIS_VULKAN) && defined(MC_GL_NV_geometry_shader_passthrough) && !(defined(IS_IRIS) && MC_VERSION == 12004)
    #define GF_NV_SHADOW_SUPPORTED
#endif
#endif

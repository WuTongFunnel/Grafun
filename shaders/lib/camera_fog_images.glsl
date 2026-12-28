#ifndef GF_CAMERA_FOG_IMAGES_GLSL
#define GF_CAMERA_FOG_IMAGES_GLSL
// The camera medium selects one cache for the whole frame.
layout(rgba16f) uniform readonly image2D gfCameraFogTransport;
layout(rgba16f) uniform readonly image2D gfCameraFogScatter;
#endif

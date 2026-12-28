#ifndef GRAFUN_TAA_JITTER_GLSL
#define GRAFUN_TAA_JITTER_GLSL

#ifndef TAA
#define djlitter vec2(0.0)
#elif defined(GF_FULLSCREEN_JITTER)
flat in vec2 gfFrameJitter;
#define djlitter gfFrameJitter
#else
uniform vec2 gfTaaJitterNdc;
#define djlitter gfTaaJitterNdc
#endif

#endif // GRAFUN_TAA_JITTER_GLSL

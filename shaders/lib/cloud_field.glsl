// Distances are in camera-relative world units, density in inverse metres.
const float gfCloudLow = MC_r + float(GF_CLOUD_BASE)/earth_factor;
const float gfCloudHigh = gfCloudLow + float(GF_CLOUD_DEPTH)/earth_factor;

vec2 gfCloudRoots(vec3 origin, vec3 dir, float radius) {
    vec3 p = origin-earth_core_position;
    float b = dot(p,dir);
    float r = length(p);
    float d = b*b-(r-radius)*(r+radius);
    if (d<0.0) return vec2(-1.0);
    return -b+vec2(-1.0,1.0)*sqrt(d);
}

float gfCloudNoise(vec3 p) {
    return textureLod(cloudNoiseTex,fract(p),0.0).r;
}

float gfCloudFBM(vec3 q, bool coarse) {
    float amplitude = 1.0;
    float sum = 0.0, weight = 0.0;
    for (int i=0; i<GF_CLOUD_FBM_OCTAVES; ++i) {
        // Use the same low frequencies for the cheaper self-shadow march.
        if (coarse && i>=3) break;
        sum += amplitude * gfCloudNoise(q);
        weight += amplitude;
        q = q*2.0 + vec3(0.37,0.19,0.53);
        amplitude *= GF_CLOUD_FBM_GAIN;
    }
    return sum / weight;
}

float gfCloudField(vec3 p, float h, bool coarse) {
    if (h<=0.0 || h>=1.0) return 0.0;
    vec3 wind = vec3(0.8,0.0,-0.6)*float(GF_CLOUD_WIND)*frameTimeCounter;
    // 16 cells per tile, preserving the original 12500 / 4 metres per cell.
    vec3 q = ((p+gfAtmosphereCameraPosition())*earth_factor-wind)/50000.0;
    float shape = gfCloudFBM(q,coarse);
    float edge = 0.15*(1.0-smoothstep(0.0,0.18,h))+0.20*h*h;
    float field = shape-0.48+0.50*(GF_CLOUD_COVER-0.5)-edge;
    return smoothstep(-0.06,0.12,field)*smoothstep(0.0,0.10,h)
        *(1.0-smoothstep(0.70,1.0,h))*GF_CLOUD_DENSITY*0.003;
}

float gfCloudHeight(vec3 p) {
    return (length(p-earth_core_position)-gfCloudLow)/(gfCloudHigh-gfCloudLow);
}


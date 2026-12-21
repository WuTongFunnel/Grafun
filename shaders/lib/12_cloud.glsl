#ifdef GF_CLOUDS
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
    vec3 q = ((p+gfAtmosphereCameraPosition())*earth_factor-wind)/12500.0;
    float shape = gfCloudFBM(q,coarse);
    float edge = 0.15*(1.0-smoothstep(0.0,0.18,h))+0.20*h*h;
    float field = shape-0.48+0.50*(GF_CLOUD_COVER-0.5)-edge;
    return smoothstep(-0.06,0.12,field)*smoothstep(0.0,0.10,h)
        *(1.0-smoothstep(0.70,1.0,h))*GF_CLOUD_DENSITY*0.003;
}

float gfCloudHeight(vec3 p) {
    return (length(p-earth_core_position)-gfCloudLow)/(gfCloudHigh-gfCloudLow);
}

float gfCloudLight(vec3 p, vec3 dir, int steps) {
    float end = min(gfCloudRoots(p,dir,gfCloudHigh).y,12000.0/earth_factor);
    float base = gfCloudRoots(p,dir,gfCloudLow).x;
    if (base>0.0) end=min(end,base);
    float tau=0.0, last=0.0;
    for(int i=1;i<=steps;++i) {
        float f=float(i)/float(steps);
        float t=f*f*end;
        vec3 s=p+dir*(0.5*(last+t));
        tau+=gfCloudField(s,gfCloudHeight(s),true)*(t-last)*earth_factor;
        last=t;
    }
    return exp(-tau);
}

void gfCloudSegment(inout vec3 color, vec3 origin, vec3 dir, float a, float b, bool cheap) {
    if (b<=a) return;
    int steps=cheap ? GF_CLOUD_STEPS/2 : GF_CLOUD_STEPS;
    float ds=(b-a)/float(steps);
    vec3 mid=origin+dir*(0.5*(a+b));
    vec3 sun=normalize(sun_world);
    bool night=dot(normalize(mid-earth_core_position),sun)<-0.04;
    vec3 L=night ? -sun : sun;
    vec3 direct=(night ? moon_color : light_color)*onlyafterT(mid,L)*sunCanReachPoint(mid,L);
    float mu=clamp(dot(dir,L),-1.0,1.0);
    const float g=0.65;
    float phase=(0.35+0.65*(1.0-g*g)/pow(1.0+g*g-2.0*g*mu,1.5))/(4.0*PI);
#if defined(Realtime_Skylight) || defined(GF_VOXEL_RT)
    vec3 zenith=normalize(mid-earth_core_position);
#if defined(SKY_VIEW_LUT) || defined(GF_VOXEL_RT)
    vec3 ambient=gfSampleSkyViewScattering(zenith) + gfTransmittedStars(mid, zenith);
#else
    vec3 ambient=atmosphere(vec3(0.0),zenith,vec3(0.0),1.0,8) + gfTransmittedStars(mid, zenith);
#endif
#else
    vec3 ambient=texelFetch(colortex14,ivec2(0,0),0).rgb/PI;
#endif
    vec3 sum=vec3(0.0);
    float T=1.0;
    for(int i=0;i<steps;++i) {
        vec3 p=origin+dir*(a+(float(i)+0.5)*ds);
        float h=gfCloudHeight(p);
        float sigma=gfCloudField(p,h,false);
        if(sigma<=0.0) continue;
        float lit=gfCloudLight(p,L,cheap ? 2 : GF_CLOUD_LIGHT_STEPS);
        vec3 source=ambient*mix(0.32,1.0,h)+direct*(phase*lit+0.025*sqrt(lit));
        float tr=exp(-sigma*ds*earth_factor);
        sum+=T*(1.0-tr)*source;
        T*=tr;
        if(T<0.005) break;
    }
    // Approximate foreground aerial perspective without fogging the sky twice.
    float airPath=min(a, max(0.0,a-max(0.0,gfCloudRoots(origin,dir,MC_ar).x)));
    float haze=exp(-airPath*earth_factor/65000.0);
    color=mix(color,sum+T*color,haze);
}
#endif

vec3 gfCloudSky(vec3 origin, vec3 dir, vec3 color, bool cheap) {
#ifdef GF_CLOUDS
    if (GF_CLOUD_COVER<=0.0) return color;
    vec2 outer=gfCloudRoots(origin,dir,gfCloudHigh);
    float a=max(0.0,outer.x), b=outer.y;
    vec2 ground=gfCloudRoots(origin,dir,MC_r);
    if(ground.x>=0.0 && ground.y>ground.x) b=min(b,ground.x);
    if(b<=a) return color;
    vec2 inner=gfCloudRoots(origin,dir,gfCloudLow);
    if(inner.y<=a || inner.x>=b)
        gfCloudSegment(color,origin,dir,a,b,cheap);
    else {
        gfCloudSegment(color,origin,dir,max(a,inner.y),b,cheap);
        gfCloudSegment(color,origin,dir,a,min(b,inner.x),cheap);
    }
#endif
    return color;
}

#ifdef GF_CLOUDS
#include "/lib/cloud_field.glsl"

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
    vec3 sun=sun_world;
    bool night=dot(normalize(mid-earth_core_position),sun)<-0.04;
    vec3 L=night ? -sun : sun;
    vec3 direct=(night ? moon_color : light_color)*onlyafterT(mid,L)*sunCanReachPoint(mid,L);
    float mu=clamp(dot(dir,L),-1.0,1.0);
    const float g=0.65;
    float phaseBase=1.0+g*g-2.0*g*mu;
    float phase=(0.35+0.65*(1.0-g*g)/(phaseBase*sqrt(phaseBase)))/(4.0*PI);
    vec3 sum=vec3(0.0);
    float T=1.0;
    for(int i=0;i<steps;++i) {
        vec3 p=origin+dir*(a+(float(i)+0.5)*ds);
        vec3 radial=p-earth_core_position;
        float radius=length(radial);
        float h=(radius-gfCloudLow)/(gfCloudHigh-gfCloudLow);
        float sigma=gfCloudField(p,h,false);
        if(sigma<=0.0) continue;
        // Diffuse sky only. Approximate incident radiance by E / pi.
        vec3 ambient=gfSkyIrradiance(dot(radial/radius,sun),radius)/PI;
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

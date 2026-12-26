
// ───────── Atmosphere: Hillaire 2020 style LUTs. Units are km. ─────────
constant float Rg=6360.0, Rt=6460.0;
constant float3 RAY=float3(5.802e-3,13.558e-3,33.1e-3);
constant float3 OZO=float3(0.650e-3,1.881e-3,0.085e-3);
constant float MIE_S=3.996e-3, MIE_A=4.4e-4;

struct Med { float3 sr; float sm; float3 ext; };
inline Med medium(float h,float haze){
    float dr=exp(-h/8.0), dm=exp(-h/1.2)*haze, doz=max(0.0,1.0-abs(h-25.0)/15.0);
    Med m; m.sr=RAY*dr; m.sm=MIE_S*dm; m.ext=m.sr+(MIE_S+MIE_A)*dm+OZO*doz; return m;
}
inline float raySphere(float r,float mu,float R){ float d=r*r*(mu*mu-1.0)+R*R; if(d<0) return -1; float s=sqrt(d); float t0=-r*mu-s,t1=-r*mu+s; return t0>0?t0:(t1>0?t1:-1); }
inline float phR(float c){ return 3.0/(16.0*PI)*(1+c*c); }
inline float phM(float c,float g){ float k=3.0/(8.0*PI)*(1-g*g)/(2+g*g); return k*(1+c*c)/pow(max(1e-4,1+g*g-2*g*c),1.5); }
inline float phHG(float c,float g){ return (1-g*g)/(4*PI*pow(max(1e-4,1+g*g-2*g*c),1.5)); }

inline float2 trUV(float r,float mu){
    float H=sqrt(Rt*Rt-Rg*Rg), rho=sqrt(max(0.0,r*r-Rg*Rg));
    float d=max(0.0,-r*mu+sqrt(max(0.0,r*r*(mu*mu-1)+Rt*Rt)));
    float dmin=Rt-r,dmax=rho+H; return float2((d-dmin)/(dmax-dmin),rho/H);
}
inline float3 sunT(texture2d<float> tr,float r,float mu){
    float3 t=tr.sample(sLinear,trUV(r,mu),level(0)).rgb;
    // fade as the disc drops behind the planet
    float sh=Rg/r, ch=-sqrt(max(0.0,1-sh*sh));
    return t*smoothstep(-0.0047*sh,0.0047*sh,mu-ch);
}

kernel void atmTransmittance(texture2d<float,access::write> o [[texture(0)]], constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+0.5)/float2(o.get_width(),o.get_height());
    float H=sqrt(Rt*Rt-Rg*Rg), rho=H*uv.y, r=sqrt(rho*rho+Rg*Rg);
    float dmin=Rt-r,dmax=rho+H,d=dmin+uv.x*(dmax-dmin);
    float mu=d==0?1.0:(H*H-rho*rho-d*d)/(2*r*d); mu=clamp(mu,-1.0,1.0);
    float3 od=0; const int N=40; float dt=d/N;
    for(int i=0;i<N;i++){ float t=(i+0.5)*dt; float h=sqrt(r*r+t*t+2*r*mu*t)-Rg; od+=medium(h,U.air.x).ext*dt; }
    o.write(float4(exp(-od),1),id);
}

kernel void atmMulti(texture2d<float,access::write> o [[texture(0)]], texture2d<float> tr [[texture(1)]], constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+0.5)/float2(o.get_width(),o.get_height());
    float mus=uv.x*2-1, r=Rg+0.01+uv.y*(Rt-Rg-0.02);
    float3 sun=float3(sqrt(max(0.0,1-mus*mus)),mus,0);
    float3 L2=0,F=0; const int ND=64;
    for(int k=0;k<ND;k++){
        float ct=1-2*(k+0.5)/ND, ph=PI*(1+sqrt(5.0))*k, st=sqrt(1-ct*ct);
        float3 d=float3(st*cos(ph),ct,st*sin(ph));
        float tg=raySphere(r,d.y,Rg), tt=raySphere(r,d.y,Rt); float T=tg>0?tg:tt;
        const int N=20; float dt=T/N; float3 thr=1;
        for(int i=0;i<N;i++){
            float t=(i+0.5)*dt; float3 p=float3(0,r,0)+d*t; float rr=length(p);
            Med m=medium(rr-Rg,U.air.x); float3 a=exp(-m.ext*dt); float3 sc=m.sr+m.sm;
            float3 intg=(1-a)/max(m.ext,1e-7);
            L2+=thr*sc*intg*sunT(tr,rr,dot(p/rr,sun))/(4*PI);
            F +=thr*sc*intg; thr*=a;
        }
        if(tg>0){ float3 p=float3(0,r,0)+d*tg; float3 n=normalize(p); L2+=thr*sunT(tr,Rg,dot(n,sun))*max(0.0,dot(n,sun))*0.06/PI; }
    }
    L2/=ND; F/=ND;
    o.write(float4(L2/(1-F),1),id);
}

inline float3 multiS(texture2d<float> ms,float r,float mus){ return ms.sample(sLinear,float2(mus*0.5+0.5,(r-Rg)/(Rt-Rg)),level(0)).rgb; }

// sky-view: x = azimuth from the light (0..pi), y = elevation with horizon focus. slice 0 sun, 1 moon
kernel void atmSky(texture2d_array<float,access::write> o [[texture(0)]], texture2d<float> tr [[texture(1)]], texture2d<float> ms [[texture(2)]],
                   constant FrameU& U [[buffer(0)]], uint3 id [[thread_position_in_grid]]){
    float2 uv=float2((id.x+0.5)/o.get_width(),(id.y+0.5)/o.get_height());
    float az=uv.x*uv.x*PI; float v=uv.y*2-1; float el=sign(v)*v*v*PI*0.5;
    float ls=id.z==0?U.sun.y:U.moon.y; float3 l=float3(sqrt(max(0.0,1-ls*ls)),ls,0);
    float3 d=float3(cos(el)*cos(az),sin(el),cos(el)*sin(az));
    float r=Rg+0.012; float tg=raySphere(r,d.y,Rg), T=tg>0?tg:raySphere(r,d.y,Rt);
    float c=dot(d,l); float pr=phR(c), pm=phM(c,0.80)*0.88+phM(c,0.2)*0.12;
    float3 S=0,thr=1; const int N=36; float tp=0;
    for(int i=0;i<N;i++){
        float s=(i+1.0)/N; float t1=T*s*s; float dt=t1-tp; float t=tp+dt*0.4; tp=t1;
        float3 p=float3(0,r,0)+d*t; float rr=length(p); float mu=dot(p/rr,l);
        Med m=medium(rr-Rg,U.air.x); float3 a=exp(-m.ext*dt); float3 st=sunT(tr,rr,mu);
        float3 j=st*(m.sr*pr+m.sm*pm)+multiS(ms,rr,mu)*(m.sr+m.sm);
        S+=thr*j*(1-a)/max(m.ext,1e-7); thr*=a;
    }
    o.write(float4(S,1),id.xy,id.z);
}

inline float3 skyLight(texture2d_array<float> sv,float3 d,float3 l,uint sl){
    float el=asin(clamp(d.y,-1.0,1.0)); float v=0.5+0.5*sign(el)*sqrt(abs(el)/(PI*0.5));
    float2 a=normalize(d.xz+1e-6), b=normalize(l.xz+1e-6);
    float az=acos(clamp(dot(a,b),-1.0,1.0));
    return sv.sample(sLinear,float2(sqrt(az/PI),v),sl,level(0)).rgb;
}
// clear sky radiance: sun + moon + airglow
inline float3 skyRad(texture2d_array<float> sv,constant FrameU& U,float3 d){
    float3 c=skyLight(sv,d,U.sun.xyz,0)*U.sun.w;
    c+=skyLight(sv,d,U.moon.xyz,1)*U.moon.w*U.moonB.rgb;
    c+=float3(0.55,0.80,1.25)*3.2e-5*(1+1.4*pow(1-sat(d.y),5.0));
    return c;
}
inline float3 lightAt(texture2d<float> tr,float3 dir,float hkm){ return sunT(tr,Rg+hkm+0.002,dir.y); }

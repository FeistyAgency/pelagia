
// ───────── Noise volumes (baked once at launch) ─────────
inline float worley3(float3 p,int per){
    int3 c=int3(floor(p)); float3 f=fract(p); float m=1e9;
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        int3 o=int3(x,y,z); int3 q=((c+o)%per+per)%per; float3 d=float3(o)+hash33(q+per*7)-f; m=min(m,dot(d,d)); }
    return 1-saturate(sqrt(m));
}
inline float3 grad3(int3 p,int per,int seed){ int3 q=((p%per)+per)%per; return normalize(hash33(q+int3(seed*131,seed*17,seed*71))*2-1+1e-5); }
inline float perlin3(float3 p,int per,int seed){
    int3 i=int3(floor(p)); float3 f=fract(p); float3 u=f*f*f*(f*(f*6-15)+10); float r[8];
    for(int k=0;k<8;k++){ int3 o=int3(k&1,(k>>1)&1,(k>>2)&1); r[k]=dot(grad3(i+o,per,seed),f-float3(o)); }
    return mix(mix(mix(r[0],r[1],u.x),mix(r[2],r[3],u.x),u.y),mix(mix(r[4],r[5],u.x),mix(r[6],r[7],u.x),u.y),u.z);
}
kernel void bakeNoise(texture3d<float,access::write> o [[texture(0)]], uint3 id [[thread_position_in_grid]]){
    float3 p=(float3(id)+0.5)/float(o.get_width());
    float pf=0,a=1,n=0; for(int i=0;i<5;i++){ int per=4<<i; pf+=a*perlin3(p*per,per,i); n+=a; a*=0.55; } pf=saturate(pf/n*1.9+0.5);
    float w0=worley3(p*4,4)*0.625+worley3(p*8,8)*0.25+worley3(p*16,16)*0.125;
    float w1=worley3(p*8,8)*0.625+worley3(p*16,16)*0.25+worley3(p*32,32)*0.125;
    float w2=worley3(p*16,16)*0.625+worley3(p*32,32)*0.375;
    float pw=remap(pf,-(1-w0),1.0,0.0,1.0); // perlin billowed by worley
    o.write(float4(saturate(pw*0.5+pf*w0*0.6),w0,w1,w2),id);
}
kernel void bakeDetail(texture3d<float,access::write> o [[texture(0)]], uint3 id [[thread_position_in_grid]]){
    float3 p=(float3(id)+0.5)/float(o.get_width());
    float a=worley3(p*4,4),b=worley3(p*8,8),c=worley3(p*16,16); o.write(float4(a*0.6+b*0.27+c*0.13,b,c,1),id);
}

// ───────── Volumetric cloudscape ─────────
struct CloudTex { texture3d<float> n; texture3d<float> d; };
inline float2 cloudCov(texture3d<float> n,constant FrameU& U,float2 xz){
    float2 w=xz-U.cloud2.yz;
    float a=n.sample(sRepeat,float3(w/46.0,0.37),level(1)).x, b=n.sample(sRepeat,float3(w/17.0,0.71),level(1)).y;
    float m=saturate((a*0.62+b*0.38-0.26)*2.0);
    float c=U.cloud.x; float thr=1-c*1.12;
    return float2(smoothstep(thr-0.06,thr+0.34,m),m);
}
inline float cloudDen(CloudTex T,constant FrameU& U,float3 p,float alt,bool fine){
    float hf=(alt-U.cloud.z)/(U.cloud.w-U.cloud.z); if(hf<=0||hf>=1) return 0;
    float2 cv=cloudCov(T.n,U,p.xz); if(cv.x<=0.01) return 0;
    float topv=mix(0.35,1.0,saturate(cv.y*1.1)); topv=mix(topv,1.0,smoothstep(0.75,1.0,U.cloud.x));
    float shape=smoothstep(0.0,0.10,hf)*(1-smoothstep(topv*0.45,topv,hf));
    float3 q=p; q.xz-=U.cloud2.yz; q.xz+=hf*U.wind.xy*0.35;      // shear with height
    float4 nz=T.n.sample(sRepeat,float3(q.x,q.y*1.25,q.z)/4.3,level(0));
    float base=nz.x*0.72+nz.z*0.28;
    float d=saturate(remap(base*shape,1-cv.x*0.80,1.0,0.0,1.0));
    if(d<=0.001) return 0;
    if(fine){ float e=T.d.sample(sRepeat,q/0.90,level(0)).x*0.68+T.d.sample(sRepeat,q/0.235+0.3,level(0)).x*0.32; e=mix(e,1-e,saturate(hf*3.5));
        d=saturate(remap(d,(1-e)*0.42*(1-d*0.6),1.0,0.0,1.0)); }
    return d*U.cloud.y*mix(0.55,1.25,hf);
}
inline float cloudOD(CloudTex T,constant FrameU& U,float3 p,float3 l){
    float od=0,tp=0; for(int i=0;i<6;i++){ float t=0.055*pow(2.05,float(i)); float dt=t-tp; float3 q=p+l*(tp+dt*0.5); tp=t;
        float alt=length(q+float3(0,Rg,0))-Rg; od+=cloudDen(T,U,q,alt,i<2)*dt; }
    return od;
}
inline float cirrus(texture3d<float> n,constant FrameU& U,float2 xz){
    float2 w=xz-U.cloud2.yz*1.8; float2 a=float2(w.x*0.6+w.y*0.8,-w.x*0.8+w.y*0.6);
    float2 warp=float2(n.sample(sRepeat,float3(w/60,0.2),level(0)).x,n.sample(sRepeat,float3(w/60,0.6),level(0)).x)*9;
    float s=n.sample(sRepeat,float3((a.x+warp.x)/70,(a.y+warp.y)/11,0.15),level(0)).x*0.6+n.sample(sRepeat,float3((a.x+warp.y)/26,(a.y+warp.x)/3.6,0.55),level(0)).y*0.4;
    float big=n.sample(sRepeat,float3(w/110,0.85),level(0)).x;
    return sq(saturate((s*0.65+big*0.5-0.62+U.cloud2.x*0.35)*2.4))*U.cloud2.x;
}

float4 marchClouds(CloudTex T,texture2d<float> tr,texture2d_array<float> sv,constant FrameU& U,float3 d,int steps,float jit){
    float3 C=0; float A=1; if(d.y<-0.002) return float4(0,0,0,1);
    float r=Rg+0.02; d.y=max(d.y,0.0008);
    float t0=raySphere(r,d.y,Rg+U.cloud.z), t1=raySphere(r,d.y,Rg+U.cloud.w);
    float cs=dot(d,U.sun.xyz), cm_=dot(d,U.moon.xyz);
    float hm=(U.cloud.z+U.cloud.w)*0.5;
    float3 Es=lightAt(tr,U.sun.xyz,hm)*U.sun.w, Em=lightAt(tr,U.moon.xyz,hm)*U.moon.w*U.moonB.rgb;
    float3 up=skyRad(sv,U,float3(0,1,0)), hz=skyRad(sv,U,normalize(float3(d.x,0.22,d.z)));
    float3 amb=mix(up,hz,0.45)*1.05; { float hv=smoothstep(0.5,0.95,U.cloud.x)*saturate(U.cloud.w/4.0); amb=mix(amb,lum(amb)*float3(0.93,1.0,1.06),0.72*hv); }
    float3 floorL=(amb*PI+Es*max(0.0,U.sun.y))*0.055/PI;
    float ph[3],pm[3]; float g=1; for(int i=0;i<3;i++){ ph[i]=mix(phHG(cs,0.82*g),phHG(cs,-0.22*g),0.42); pm[i]=mix(phHG(cm_,0.82*g),phHG(cm_,-0.22*g),0.42); g*=0.5; }
    float heavy=smoothstep(0.55,0.95,U.cloud.x)*saturate(U.cloud.w/4.0); float span=min(t1-t0,30.0); float dist=t0+span*0.3; float wsum=0,dsum=0;
    if(U.cloud.x>0.01 && t0<190){
        float dt=max(span/steps,0.028)*1.0; float t=t0+dt*jit; float tend=t0+span;
        for(int i=0;i<steps&&A>0.012&&t<tend;i++){
            float3 p=d*t; p.y+=0.02; float alt=length(p+float3(0,Rg,0))-Rg;
            float den=cloudDen(T,U,p,alt,true); float tt=t; t+=dt; if(den<=0.002) continue;
            float hf=saturate((alt-U.cloud.z)/(U.cloud.w-U.cloud.z));
            float od=cloudOD(T,U,p,U.sun.y>-0.06?U.sun.xyz:U.moon.xyz);
            float3 L=0; float a=1,b=1; for(int k=0;k<3;k++){ float e=a*exp(-od*b); L+=(Es*ph[k]+Em*pm[k])*e; a*=0.52; b*=0.28; }
            L*=1+0.6*hf;
            float ao=mix(mix(0.36,0.15,heavy),1.0,hf*hf*0.5+hf*0.5)*exp(-den*0.010);
            float3 J=L+amb*ao+floorL*(1-hf);
            float s=exp(-den*dt); float w=A*(1-s); C+=w*J; A*=s; dsum+=w*tt; wsum+=w;
        }
        if(wsum>1e-4) dist=dsum/wsum;
    }
    // air between us and the cloud
    float3 be=(RAY*0.8+MIE_S*U.air.x*0.75)*1.05; float fgd=U.air.y*min(dist,0.22/max(d.y,0.006))*1.6; float3 Ta=exp(-be*dist-fgd);
    float3 sky=skyRad(sv,U,d); sky=mix(sky,mix(sky,amb,0.75)*mix(1.0,0.42,heavy),smoothstep(0.45,0.9,U.cloud.x));
    C=C*Ta+(1-Ta)*sky*(1-A);
    // curtains of rain close the horizon
    { float Tr=exp(-(U.cloud2.w*0.10+heavy*0.045)*min(dist,140.0)); C=C*Tr+sky*(1-Tr)*mix(1.0,0.9,U.cloud2.w); A*=Tr; }
    // high ice behind it
    if(U.cloud2.x>0.01){ float tc=raySphere(r,d.y,Rg+9.2); float3 p=d*tc; float ci_=cirrus(T.n,U,p.xz)*exp(-tc/160)*smoothstep(0.0,0.06,d.y);
        float3 E9=lightAt(tr,U.sun.xyz,9.0)*U.sun.w; float3 lc=E9*(phHG(cs,0.75)*0.55+phHG(cs,0.1)*0.6)*mix(0.45,1.0,smoothstep(-0.03,0.12,U.sun.y))+Em*(phHG(cm_,0.75)*0.5+0.05)+up*0.7;
        float op=saturate(ci_*0.75); float3 tc3=exp(-be*0.35*tc); C+=A*op*(lc*tc3+sky*(1-tc3)); A*=1-op; }
    return float4(C,A);
}

inline float3 viewDirCV(float2 uv,constant FrameU& U){ // cloud-view param: azimuth/elevation around heading
    float az=U.fwd.w+(uv.x-0.5)*U.cview.x; float el=mix(U.cview.y,U.cview.z,uv.y*uv.y);
    return float3(cos(el)*cos(az),sin(el),cos(el)*sin(az));
}
struct SliceU { uint start,count,stride,pad1; };   // interleaved rows, so every slice costs the same
kernel void cloudView(texture2d<float,access::write> o [[texture(0)]], texture3d<float> n [[texture(1)]], texture3d<float> dt [[texture(2)]], texture2d<float> tr [[texture(3)]], texture2d_array<float> sv [[texture(4)]],
                      constant FrameU& U [[buffer(0)]], constant SliceU& S [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
    uint2 p=uint2(id.x,id.y*S.stride+S.start); if(p.y>=o.get_height()) return;
    float2 uv=(float2(p)+0.5)/float2(o.get_width(),o.get_height());
    o.write(marchClouds(CloudTex{n,dt},tr,sv,U,viewDirCV(uv,U),190,ign(float2(p))),p);
}
inline float3 domeDir(float2 uv){ float az=uv.x*2*PI, el=uv.y*uv.y*PI*0.5; return float3(cos(el)*cos(az),sin(el),cos(el)*sin(az)); }
inline float2 domeUV(float3 d){ return float2(atan2(d.z,d.x)/(2*PI),sqrt(saturate(asin(saturate(d.y))/(PI*0.5)))); }
kernel void cloudDome(texture2d<float,access::write> o [[texture(0)]], texture3d<float> n [[texture(1)]], texture3d<float> dt [[texture(2)]], texture2d<float> tr [[texture(3)]], texture2d_array<float> sv [[texture(4)]],
                      constant FrameU& U [[buffer(0)]], constant SliceU& S [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
    uint2 p=uint2(id.x,id.y*S.stride+S.start); if(p.y>=o.get_height()) return;
    float2 uv=(float2(p)+0.5)/float2(o.get_width(),o.get_height());
    o.write(marchClouds(CloudTex{n,dt},tr,sv,U,domeDir(uv),64,ign(float2(p))),p);
}
// full environment used for reflections and ambient light
kernel void envBuild(texture2d<float,access::write> o [[texture(0)]], texture2d<float> ca [[texture(1)]], texture2d<float> cb [[texture(2)]], texture2d_array<float> sv [[texture(3)]],
                     constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+0.5)/float2(o.get_width(),o.get_height()); float3 d=domeDir(uv);
    float4 c=mix(ca.sample(sDome,uv),cb.sample(sDome,uv),U.cview.w);
    float3 s=skyRad(sv,U,d)*c.a+c.rgb;
    s+=U.air.w*float3(0.55,0.62,1.0)*(1-c.a)*exp(-3.0*(1-dot(normalize(d.xz+1e-5),float2(cos(U.bolt.x),sin(U.bolt.x)))))*0.35;
    o.write(float4(s,1),id);
}
// soft cloud shadows drifting over the sea: 48 km square centred on the camera
kernel void cloudShadow(texture2d<float,access::write> o [[texture(0)]], texture3d<float> n [[texture(1)]], texture3d<float> dt [[texture(2)]], constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float2 xz=((float2(id)+0.5)/float2(o.get_width(),o.get_height())-0.5)*48.0;
    float3 l=U.sun.y>0.02?U.sun.xyz:U.moon.xyz; float od=0; CloudTex T{n,dt};
    if(l.y>0.01) for(int i=0;i<8;i++){ float hf=(i+0.5)/8; float alt=mix(U.cloud.z,U.cloud.w,hf); float s=min(alt/max(l.y,0.05),25.0); float3 p=float3(xz.x+l.x*s,alt,xz.y+l.z*s); od+=cloudDen(T,U,p,alt,false)*(U.cloud.w-U.cloud.z)/8; }
    float heavy=smoothstep(0.55,0.92,U.cloud.x); o.write(float4(exp(-od*0.5)*mix(1.0,0.10,heavy)),id);
}

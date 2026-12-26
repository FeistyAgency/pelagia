
struct FV { float4 pos [[position]]; float2 uv; };
vertex FV fsVS(uint v [[vertex_id]]){ float2 p=float2((v<<1)&2,v&2); FV o; o.pos=float4(p*2-1,0,1); o.uv=float2(p.x,1-p.y); return o; }
inline float3 rayDir(constant FrameU& U,float2 uv){ float2 n=float2(uv.x*2-1,1-uv.y*2); return normalize(U.fwd.xyz+U.right.xyz*n.x*U.right.w+U.up.xyz*n.y*U.up.w); }

inline float3 starField(constant FrameU& U,float3 d){
    float3 e=float3(dot(U.sky3x.xyz,d),dot(U.sky3y.xyz,d),dot(U.sky3z.xyz,d)); float3 c=0;
    // milky way: galactic pole in equatorial coordinates
    float3 gp=float3(-0.8677,-0.1981,0.4560),gc=float3(-0.0549,-0.8734,-0.4838); float b=dot(e,gp),l=dot(e,gc);
    float3 g3=normalize(cross(gp,gc)); float lon=atan2(dot(e,g3),l); float2 gq=float2(lon*3.2,b*5.5);
    float dust=fbm2(gq*2.6+4,5),cl=fbm2(gq*1.4+9,4); float band=exp(-sq(b/(0.10+0.07*saturate(l))))*(0.35+0.9*saturate(l*0.6+0.5)); float rift=smoothstep(0.42,0.66,dust)*exp(-sq((b-0.015)/0.065));
    c+=float3(0.92,0.86,0.95)*band*(0.35+1.1*cl)*(1-0.82*rift)*(U.sand.w>5.5?0.5e-4:2.4e-4);
    // two layers of faint stars on a cube-ish grid
    float3 ad=abs(e); float2 fuv; int fc; if(ad.x>ad.y&&ad.x>ad.z){fuv=e.yz/ad.x;fc=e.x>0?0:1;} else if(ad.y>ad.z){fuv=e.xz/ad.y;fc=e.y>0?2:3;} else {fuv=e.xy/ad.z;fc=e.z>0?4:5;}
    float px=U.right.w*2/U.res.x;
    for(int k=0;k<2;k++){ float sc=k==0?48:120; float2 p=fuv*sc; int2 ce=int2(floor(p)); float3 h=hash33(int3(ce,fc*7+k*51)); float2 o=(fract(p)-0.15-0.7*h.xy)/sc; float r=length(o)/px;
        float mg=pow(h.z,k==0?26.0:9.0)*(k==0?1.0:0.22)*(0.6+band*2.2); float3 h2=hash33(int3(ce,fc+99)); float3 tint=mix(float3(1.05,0.90,0.76),float3(0.82,0.91,1.12),smoothstep(0.05,0.6,h2.x));
        float tw=1+0.35*sin(U.cam.w*(5+h2.y*7)+h2.z*40)*(1-saturate(d.y*1.6)); c+=tint*mg*tw*exp(-r*r*1.6)*3.2e-3; }
    return c;
}
struct StarV { float4 pos [[position]]; float sz [[point_size]]; float3 c; };
vertex StarV starVS(uint v [[vertex_id]], constant FrameU& U [[buffer(0)]], constant float4* S [[buffer(1)]]){
    float4 s=S[v]; float3 e=s.xyz; float3 d=U.sky3x.xyz*e.x+U.sky3y.xyz*e.y+U.sky3z.xyz*e.z; StarV o; float mag=fmod(s.w+10,100.0)-10; float ci_=floor((s.w+10)/100)/10;
    o.pos=U.viewProj*float4(d*1000,1); o.pos.z=0; o.pos.w=max(o.pos.w,1e-3); if(dot(d,U.fwd.xyz)<0||d.y<0.0) o.pos=float4(2,2,0,1);
    float f=pow(10.0,-0.4*mag); float tw=1+0.30*sin(U.cam.w*(6+fract(e.x*91)*7)+e.y*77)*(1-saturate(d.y*1.4)); o.sz=6; o.c=mix(float3(0.72,0.84,1.2),float3(1.15,0.78,0.52),saturate(ci_))*f*tw*2.1e-2*saturate(U.ctime.w)*smoothstep(0.0,0.14,d.y); return o;
}
fragment float4 starFS(StarV i [[stage_in]], float2 p [[point_coord]]){ float r=length(p-0.5)*2; return float4(i.c*(exp(-r*r*9)+0.05*exp(-r*r*2.5)),0); }

inline float3 moonDisc(constant FrameU& U,float3 d){
    float c=dot(d,U.moon.xyz); float R=0.00465*1.45; if(c<cos(R*1.02)) return 0;
    float3 x=normalize(cross(float3(0,1,0),U.moon.xyz)),y=cross(U.moon.xyz,x); float2 p=float2(dot(d,x),dot(d,y))/R; float r2=dot(p,p); if(r2>1) return 0;
    float3 n=normalize(x*p.x+y*p.y-U.moon.xyz*sqrt(1-r2)); float lit=saturate(dot(n,U.sun.xyz)*1.6);
    float m=fbm2(p*1.7+3.1,5),cr=fbm2(p*7+1.7,4); float alb=mix(0.55,1.0,smoothstep(0.38,0.60,m))*mix(0.86,1.06,cr); float edge=smoothstep(1.0,0.93,r2);
    return U.moonB.rgb*float3(1.0,0.96,0.90)*alb*(lit+0.012)*edge;
}
inline float4 cloudAt(constant FrameU& U,texture2d<float> a,texture2d<float> b,float3 d){
    float el=asin(clamp(d.y,-1.0,1.0)); float2 h=normalize(d.xz); float2 f=float2(cos(U.fwd.w),sin(U.fwd.w));
    // slide each cached panorama along the wind so clouds keep moving between refreshes
    float cot=min(cos(el)/max(sin(el),0.012),40.0); float2 pos=h*cot*(U.cloud.z*0.6+U.cloud.w*0.4); float2 r[2]; float ts[2]={U.ctime.x,U.ctime.y};
    for(int k=0;k<2;k++){ float2 p=pos-U.wind.xy*U.ctime.z*ts[k]; float az=atan2(p.x*-f.y+p.y*f.x,dot(p,f)); float cc=length(p)/(U.cloud.z*0.6+U.cloud.w*0.4); float e2=cot>=39.0?el:atan2(1.0,cc);
        r[k]=float2(az/U.cview.x+0.5,sqrt(saturate((e2-U.cview.y)/(U.cview.z-U.cview.y)))); }
    float2 px=0.85/float2(a.get_width(),a.get_height()); float4 A=0,B=0; const float2 o[4]={float2(-0.9,-0.35),float2(0.35,-0.9),float2(0.9,0.35),float2(-0.35,0.9)};   // rotated grid dissolves the march dither
    for(int k=0;k<4;k++){ A+=a.sample(sLinear,r[0]+o[k]*px,level(0)); B+=b.sample(sLinear,r[1]+o[k]*px,level(0)); } return mix(A,B,U.cview.w)*0.25;
}
inline float3 boltGlow(constant FrameU& U,float3 d,float cloudA){
    if(U.air.w<=0.001) return 0; float2 bd=float2(cos(U.bolt.x),sin(U.bolt.x)); float2 h=normalize(d.xz); float az=atan2(h.y*bd.x-h.x*bd.y,dot(h,bd)); float el=asin(d.y);
    float3 c=float3(0.60,0.68,1.0); float3 o=c*U.air.w*(1-cloudA)*exp(-(az*az*9+el*el*7))*0.9;
    if(U.bolt.w>0.01){ float top=0.95*atan(U.cloud.z/max(U.bolt.y,1.0)); if(el>0&&el<top){ float t=el/top; float x=0,am=0.030; float s=U.bolt.z; for(int k=0;k<6;k++){ float fr=3.0*pow(2.0,float(k)); x+=am*(vnoise(float2(t*fr,s+k*7.7))-0.5); am*=0.55; } x*=min(1.0,3*(1-t)+0.25);
        float w=0.00045; float g=exp(-sq((az-x)/w))+0.055*exp(-abs(az-x)/0.0055); float bx=0; am=0.05; float t2=saturate((0.62-t)/0.62); for(int k=0;k<5;k++){ float fr=4.0*pow(2.0,float(k)); bx+=am*(vnoise(float2(t*fr,s+40+k*3.1))-0.5); am*=0.55; } if(t<0.62&&t>0.2) g+=0.5*exp(-sq((az-x-bx*t2-0.022*t2)/(w*0.8)));
        o+=c*g*U.bolt.w*5.0; } }
    return o;
}
fragment float4 skyFS(FV i [[stage_in]], constant FrameU& U [[buffer(0)]], texture2d_array<float> sv [[texture(0)]], texture2d<float> ca [[texture(1)]], texture2d<float> cb [[texture(2)]], texture2d<float> tr [[texture(3)]], texture2d<float> env [[texture(4)]]){
    float3 d=rayDir(U,i.uv); d.y=max(d.y,0.0006); d=normalize(d); float3 s=skyRad(sv,U,d); float4 c=cloudAt(U,ca,cb,d); float hide=smoothstep(0.10,0.75,c.a);
    float3 T=sunT(tr,Rg+0.012,d.y); float cs=dot(d,U.sun.xyz);
    if(cs>0.9998){ float r=acos(min(cs,1.0))/0.00465; float ld=sqrt(saturate(1-r*r)); s+=T*U.sun.w*smoothstep(1.03,0.97,r)*(0.4+0.6*ld)*260*hide; }
    if(U.ctime.w>0.02&&d.y>-0.01) s+=starField(U,d)*hide*U.ctime.w*T*smoothstep(0.0,0.12,d.y);
    s+=moonDisc(U,d)*T*hide*mix(0.55,0.16,U.ctime.w);
    float3 o=s*c.a+c.rgb;
    { float od=(U.air.y*U.air.y*7.0+U.air.y*0.5)*min(0.11/max(d.y,0.004),14.0)+U.cloud2.w*0.22*min(0.12/max(d.y,0.004),20.0); float Tf=exp(-od); o=o*Tf+env.sample(sDome,domeUV(normalize(float3(d.x,0.22,d.z))),level(3.5)).rgb*(1-Tf); }
    o+=boltGlow(U,d,c.a);
    return float4(o,1);
}

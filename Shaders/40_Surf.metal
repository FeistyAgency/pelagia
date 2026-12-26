
// ───────── Surf zone: momentum-conserving shallow water (Stelling & Duinmeijer 2003) over a real sandbar beach ─────────
// x is offshore distance (m), z is alongshore (periodic).
inline float bedH(float x,float z,float Lz,float tide){
    float a=2*PI*z/Lz; float cusp=sin(a*13+1.3*sin(a*2))*0.5+0.5*sin(a*5+0.8);
    float xs=x+2.2*sin(a*3+0.7)+3.4*sin(a+2.1)+cusp*1.1*smoothstep(25.0,-6.0,x);
    float b;
    if(xs<0) { float u=-xs; b=0.052*u; b=mix(b,2.6+0.018*(u-30),smoothstep(22.0,38.0,u)); }
    else b=-0.135*pow(xs+0.35,0.6667)+0.135*pow(0.35,0.6667)-0.045*xs*exp(-xs/14.0);
    float rip=smoothstep(0.55,0.95,sin(a*2+0.9+0.35*sin(a*3)));
    // Bars are built by the waves that break on them, so they sit at breaking depth. Here they follow the tide directly, which keeps the surf alive at every hour.
    float bx=x-(60+13*sin(a*2+2.4)+7*sin(a*5)); float cr=tide-1.30+0.34*sin(a*3+0.3)+0.18*sin(a*7+1.7);
    b+=(1-0.85*rip)*clamp(cr-b,0.0,1.5)*exp(-sq(bx/(bx<0?12.0:22.0)));
    float bi=x-(22+5.5*sin(a*3+1.1)+3.5*sin(a*7+0.4)); b+=(1-0.6*rip)*clamp(tide-0.56+0.16*sin(a*4+2.0)+0.08*sin(a*9)-b,0.0,1.5)*exp(-sq(bi/(bi<0?7.0:12.0)));   // inner bar: the shore break people stand and watch
    float b2=x-(178+9*sin(a+0.4)); b+=0.55*exp(-sq(b2/30));
    return b;
}
kernel void sweBed(texture2d<float,access::write> o [[texture(0)]], constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float2 p=U.swe.xy+(float2(id)+0.5)*U.swe.z; o.write(float4(bedH(p.x,p.y,U.swe2.y*U.swe.z,U.sea.x)),id);
}
inline float2 sweOff(texture2d_array<float> disp,constant FrameU& U,float2 p){
    float e=disp.sample(sRepeat,p/U.L.x,0,level(0)).y+disp.sample(sRepeat,p/U.L.y,1,level(1)).y;
    // set waves: slow envelope makes lulls and sets, the way real swell groups arrive
    return float2(e*U.swe2.w,0);
}
kernel void sweReset(texture2d<float,access::write> o [[texture(0)]], texture2d<float,access::write> f [[texture(1)]], texture2d<float,access::write> uv [[texture(2)]], texture2d<float> bed [[texture(3)]], constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float b=bed.read(id).x; o.write(float4(max(0.0,U.sea.x-b),0,0,b),id); f.write(float4(0,0,0,0),id); uv.write(float4(0),id);
}
struct SweP { float dt; float t; float p0,p1; };
#define RS(X,Y) S.read(uint2(uint(clamp(int(X),0,nx-1)),uint(((Y)+nz)%nz)))
#define RB(X,Y) RS(X,Y).w
inline float faceH(float hl,float hr,float bl,float br,float u){
    float el=hl+bl,er=hr+br; float e=u>1e-4?el:(u<-1e-4?er:max(el,er)); return max(0.0,e-max(bl,br));
}
kernel void sweMom(texture2d<float,access::read> S [[texture(0)]], texture2d<float,access::write> O [[texture(1)]], texture2d<float,access::read> bed [[texture(2)]],
                   constant FrameU& U [[buffer(0)]], constant SweP& P [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
    int nx=int(U.swe2.x),nz=int(U.swe2.y),i=id.x,j=id.y; float idx=1/U.swe.z;
    float4 c=RS(i,j),e=RS(i+1,j),w=RS(i-1,j),n=RS(i,j+1),s=RS(i,j-1),ee=RS(i+2,j),nn=RS(i,j+2),se=RS(i+1,j-1),nw=RS(i-1,j+1),ne=RS(i+1,j+1);
    float bc=c.w,be=e.w,bw=w.w,bn=n.w,bs=s.w,bee=ee.w,bnn=nn.w,bse=se.w,bnw=nw.w,bne=ne.w;
    // face fluxes
    float qx =faceH(c.x,e.x,bc,be,c.y)*c.y, qxw=faceH(w.x,c.x,bw,bc,w.y)*w.y, qxe=faceH(e.x,ee.x,be,bee,e.y)*e.y;
    float qz =faceH(c.x,n.x,bc,bn,c.z)*c.z, qzs=faceH(s.x,c.x,bs,bc,s.z)*s.z, qzn=faceH(n.x,nn.x,bn,bnn,n.z)*n.z;
    float qze=faceH(e.x,ne.x,be,bne,e.z)*e.z, qzse=faceH(se.x,e.x,bse,be,se.z)*se.z;
    float qxn=faceH(n.x,ne.x,bn,bne,n.y)*n.y, qxnw=faceH(nw.x,n.x,bnw,bn,nw.y)*nw.y;
    float u=c.y,v=c.z,g=G; const float eps=0.004;
    { float hf=faceH(c.x,e.x,bc,be,u); float hb=max(0.5*(c.x+e.x),0.02);
      if(i>=nx-1||hf<=eps) u=0; else {
        float qE=0.5*(qx+qxe),qW=0.5*(qxw+qx); float uE=qE>=0?c.y:e.y,uW=qW>=0?w.y:c.y;
        float qN=0.5*(qz+qze),qS=0.5*(qzs+qzse); float uN=qN>=0?c.y:n.y,uS=qS>=0?s.y:c.y;
        float adv=((qE*uE-qW*uW)-c.y*(qE-qW)+(qN*uN-qS*uS)-c.y*(qN-qS))*idx/hb;
        u=c.y-P.dt*(clamp(adv,-60.0,60.0)+g*((e.x+be)-(c.x+bc))*idx);
        u+=P.dt*0.9*(e.y+w.y+n.y+s.y-4*c.y)*idx*idx*0.10;                      // eddy viscosity
        u/=1+P.dt*g*0.00045*abs(u)/pow(max(hf,0.03),1.3333); u=clamp(u,-11.0,11.0); } }
    { float hf=faceH(c.x,n.x,bc,bn,v); float hb=max(0.5*(c.x+n.x),0.02);
      if(hf<=eps) v=0; else {
        float qN=0.5*(qz+qzn),qS=0.5*(qzs+qz); float vN=qN>=0?c.z:n.z,vS=qS>=0?s.z:c.z;
        float qE=0.5*(qx+qxn),qW=0.5*(qxw+qxnw); float vE=qE>=0?c.z:e.z,vW=qW>=0?w.z:c.z;
        float adv=((qN*vN-qS*vS)-c.z*(qN-qS)+(qE*vE-qW*vW)-c.z*(qE-qW))*idx/hb;
        v=c.z-P.dt*(clamp(adv,-60.0,60.0)+g*((n.x+bn)-(c.x+bc))*idx);
        v+=P.dt*0.9*(e.z+w.z+n.z+s.z-4*c.z)*idx*idx*0.10;
        v/=1+P.dt*g*0.00045*abs(v)/pow(max(hf,0.03),1.3333); v=clamp(v,-11.0,11.0); } }
    O.write(float4(c.x,u,v,c.w),id);
}
kernel void sweMass(texture2d<float,access::read> S [[texture(0)]], texture2d<float,access::write> O [[texture(1)]], texture2d<float,access::read> bed [[texture(2)]], texture2d_array<float> disp [[texture(3)]],
                    constant FrameU& U [[buffer(0)]], constant SweP& P [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
    int nx=int(U.swe2.x),nz=int(U.swe2.y),i=id.x,j=id.y; float idx=1/U.swe.z;
    float4 c=RS(i,j),e=RS(i+1,j),w=RS(i-1,j),n=RS(i,j+1),s=RS(i,j-1);
    float bc=c.w,be=e.w,bw=w.w,bn=n.w,bs=s.w;
    float qe=i>=nx-1?0:faceH(c.x,e.x,bc,be,c.y)*c.y, qw=i<=0?0:faceH(w.x,c.x,bw,bc,w.y)*w.y;
    float qn=faceH(c.x,n.x,bc,bn,c.z)*c.z, qs=faceH(s.x,c.x,bs,bc,s.z)*s.z;
    float h=max(0.0,c.x-P.dt*idx*(qe-qw+qn-qs)); float u=c.y,v=c.z;
    float2 p=U.swe.xy+(float2(id)+0.5)*U.swe.z; float r=smoothstep(U.swe2.z,U.swe.x+U.swe2.x*U.swe.z,p.x);
    if(r>0){ float hd=max(1.0,U.sea.x-bc); float et=sweOff(disp,U,p).x; float lim=0.40*hd; et=lim*tanh(clamp(et/lim,-4.0,4.0)); /* depth-limited: bigger waves have already broken outside */ float ht=max(0.0,hd+et);
        r=r*r*min(1.0,P.dt*22); h=mix(h,ht,r); u=mix(u,-et*sqrt(G/hd),r); v=mix(v,0.0,r); }
    if((as_type<uint>(h)&0x7f800000u)==0x7f800000u||(as_type<uint>(u+v)&0x7f800000u)==0x7f800000u||h>16.0){ h=max(0.0,U.sea.x-bc); u=0; v=0; }
    float umax=2.2*sqrt(G*max(h,0.02))+0.6; u=clamp(u,-umax,umax); v=clamp(v,-umax,umax);
    float nb=bed.read(id).x; O.write(float4(max(0.0,h+(h>0.0?bc-nb:0.0)),u,v,nb),id);   // follow the slowly shifting bars without disturbing the surface
}
// foam, wetness and advected texture coordinates. F: fresh whitewater, lace, wet sand, aeration/sand in suspension
kernel void sweFoam(texture2d<float> S [[texture(0)]], texture2d<float> F0 [[texture(1)]], texture2d<float,access::write> F1 [[texture(2)]], texture2d<float> V0 [[texture(3)]], texture2d<float,access::write> V1 [[texture(4)]],
                    texture2d<float> Sp [[texture(5)]], texture2d<float,access::write> D [[texture(6)]], constant FrameU& U [[buffer(0)]], constant SweP& P [[buffer(1)]], uint2 id [[thread_position_in_grid]]){
    int nx=int(U.swe2.x),nz=int(U.swe2.y),i=id.x,j=id.y; float2 sz=float2(nx,nz);
    float4 c=RS(i,j),w=RS(i-1,j),e=RS(i+1,j),n=RS(i,j+1),s=RS(i,j-1);
    float2 vel=float2(0.5*(c.y+w.y),0.5*(c.z+s.z)); float bc=c.w; float rate=(c.x-Sp.read(id).x)/P.p0;   // rise rate: the breaking detector
    float sp=length(vel); float2 back=(float2(id)+0.5-vel*P.dt/U.swe.z);
    float2 uvb=back/sz; constexpr sampler sw(filter::linear,s_address::clamp_to_edge,t_address::repeat);
    float4 f=F0.sample(sw,uvb); float4 v=V0.sample(sw,uvb);
    float cel=sqrt(G*max(c.x,0.05));
    float grad=length(float2(e.x-w.x+e.w-w.w,n.x-s.x+n.w-s.w))*0.5/U.swe.z;
    float br=saturate((rate-0.55*cel)/(0.6*cel))*smoothstep(0.05,0.22,c.x)+saturate((grad-0.42)*2.6)*smoothstep(0.08,0.3,c.x);
    float swash=c.x>0.006&&c.x<0.25?saturate(sp-0.9)*0.55*saturate(1-c.x*4):0;   // leading edge froth
    f.x=saturate(max(f.x*exp(-P.dt/1.25),saturate(br)*step(0.02,c.x)));
    f.y=min(0.86,f.y*exp(-P.dt/(c.x<0.3?9.0:19.0))+(f.x*1.0+swash*0.9)*P.dt*0.60*(1-f.y));
    f.w=saturate(f.w*exp(-P.dt/9.0)+f.x*P.dt*0.8);
    float wet=max(F0.read(id).z*0.6+0.1*(F0.read(uint2(max(i-1,0),j)).z+F0.read(uint2(min(i+1,nx-1),j)).z+F0.read(uint2(i,(j+1)%nz)).z+F0.read(uint2(i,(j+nz-1)%nz)).z),0.0); wet=c.x>0.006?1.0:max(0.0,wet-P.dt/55.0);             // sand dries over a minute
    f.z=wet; if(c.x<0.004){ f.x*=0.9; f.y*=exp(-P.dt/2.5);}                             // foam left on sand pops
    F1.write(f,id);
    // two phases of advected coordinates so foam stretches with the flow, then renews
    float T=7.0; float a=fmod(P.t,T),b=fmod(P.t+T*0.5,T); v+=float4(vel,vel)*P.dt;
    if(a<P.dt) v.xy=0; if(b<P.dt) v.zw=0; V1.write(v,id);
    // smoothed surface for shading
    float eta[9]; float hs9[9]; int k=0; float es=0,ew=0; for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){ float4 q4=RS(i+x,j+y); hs9[k]=q4.x; eta[k]=q4.x+q4.w; if(q4.x>0.006){ es+=eta[k]; ew+=1; } k++; }
    float lev=ew>0?es/ew:bc-0.25; for(int m=0;m<9;m++) if(hs9[m]<=0.006) eta[m]=min(lev,eta[m]);   // carry the water level into dry cells so the waterline is a smooth contour
    bool wetc=c.x>0.006; float surfE=wetc?c.x+bc:lev; float dep=wetc?c.x:min(lev-bc,0.0);
    float sx=((eta[2]+2*eta[5]+eta[8])-(eta[0]+2*eta[3]+eta[6]))/(8*U.swe.z), sy=((eta[6]+2*eta[7]+eta[8])-(eta[0]+2*eta[1]+eta[2]))/(8*U.swe.z);
    D.write(float4(surfE,sx,sy,dep),id);
}

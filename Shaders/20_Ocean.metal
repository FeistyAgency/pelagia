
// ───────── Spectral ocean: 4 cascades of 256² FFT ─────────
constant uint N=256;
struct Cplx4 { float4 a; float4 b; };   // four complex numbers
struct HCplx4 { half4 a; half4 b; };    // same, packed for memory: half the bandwidth
inline Cplx4 up4(HCplx4 h){ return Cplx4{float4(h.a),float4(h.b)}; }
inline HCplx4 dn4(Cplx4 c){ return HCplx4{half4(c.a),half4(c.b)}; }

inline float omegaK(float k){ return sqrt(G*k*(1+k*k/(370.0*370.0))); }

inline float spreadD(float s,float c){ // cos^{2s}(theta/2)
    float n=0.5/sqrt(PI)*sqrt(s+0.25+1.0/(32.0*s+16.0));
    return n*exp(s*log(max(1e-6,0.5*(1+c))));
}
inline float partE(constant Part& p,float w,float2 kd){
    float wp=p.a.x; if(p.a.z<=0) return 0;
    float x=wp/w; if(1/x>p.b.z) return 0;
    float sig=w<=wp?0.07:0.09; float r=exp(-sq(w-wp)/(2*sq(sig*wp)));
    float x4=x*x*x*x;
    float S=p.a.z*G*G/(w*w*w*w*w)*exp(-1.25*x4)*pow(p.a.y,r);
    float s,c=dot(kd,p.b.xy);
    if(p.b.w<0.5){ s=p.a.w*(w<wp?pow(w/wp,5.0):pow(w/wp,-2.2)); s=max(s,0.6);
        // short waves run a little against the wind too, as real ones do
        return S*mix(spreadD(s,c),1/(2*PI),0.06*smoothstep(1.0,4.0,w/wp)); }
    s=p.a.w*min(1.0,pow(w/wp,5.0)); s*=min(1.0,pow(w/wp,-2.5)); S*=smoothstep(p.b.z,p.b.z*0.75,w/wp);
    return S*spreadD(max(s,1.0),c);
}
inline float2 gauss2(uint2 q,uint c,uint seed){
    uint3 h=pcg3(uint3(q.x+c*4099u,q.y,seed)); float2 u=max(float2(h.xy)*(1.0/4294967295.0),1e-7);
    float r=sqrt(-2*log(u.x)),t=2*PI*u.y; return r*float2(cos(t),sin(t));
}
inline float2 h0at(int2 m,uint c,constant SpecU& S){
    float2 k=2*PI/S.L[c]*float2(m); float kl=length(k);
    if(kl<S.kmin[c]||kl>=S.kmax[c]||kl<1e-6) return 0;
    float w=omegaK(kl); float2 kd=k/kl; float E=0;
    for(int i=0;i<5;i++) E+=partE(S.p[i],w,kd);
    if(S.misc.z>0) E*=mix(1.0,smoothstep(0.25,-0.15,kd.x),S.misc.z);
    float dk=2*PI/S.L[c]; float dwdk=(G*(1+3*kl*kl/(370.0*370.0)))/(2*w);
    float a=sqrt(max(0.0,E*dwdk/kl*dk*dk));
    uint2 q=uint2(m+int2(512));
    return (gauss2(q,c,S.seed.x)*S.misc.x+gauss2(q,c,S.seed.y)*S.misc.y)*a*0.5;
}

kernel void oceanInit(device float4* h0 [[buffer(0)]], constant SpecU& S [[buffer(1)]], uint3 id [[thread_position_in_grid]]){
    int2 m=int2(id.xy); m=select(m,m-int(N),m>=int(N/2));
    float2 a=h0at(m,id.z,S), b=h0at(-m,id.z,S);
    if(m.x==-int(N/2)||m.y==-int(N/2)){a=0;b=0;}
    h0[id.z*N*N+id.y*N+id.x]=float4(a,b.x,-b.y);
}

inline float2 cm(float2 a,float2 b){ return float2(a.x*b.x-a.y*b.y,a.x*b.y+a.y*b.x); }
inline float2 ci(float2 a){ return float2(-a.y,a.x); }

kernel void oceanEvolve(device const float4* h0 [[buffer(0)]], device HCplx4* o [[buffer(1)]], constant FrameU& U [[buffer(2)]], uint3 id [[thread_position_in_grid]]){
    uint ix=id.z*N*N+id.y*N+id.x; int2 m=int2(id.xy); m=select(m,m-int(N),m>=int(N/2));
    float2 k=2*PI/U.L[id.z]*float2(m); float kl=max(length(k),1e-6);
    // Phase as wrapped 32-bit fixed point turns: exact for any absolute time, so the sea never loops and never drifts.
    float turnsPerTick=omegaK(kl)/(2*PI*4096.0);
    uint f=uint(turnsPerTick*4294967296.0);
    float ph=float(f*U.tick.x)*(2*PI/4294967296.0);
    float s,c=0; s=sincos(ph,c);
    float4 h=h0[ix]; float2 H=cm(h.xy,float2(c,-s))+cm(h.zw,float2(c,s));
    float2 iH=ci(H); float2 u=k/kl;
    float2 Dx=iH*u.x, Dz=iH*u.y, hx=iH*k.x, hz=iH*k.y;
    float2 Dxx=-H*k.x*u.x, Dzz=-H*k.y*u.y, Dxz=-H*k.x*u.y;
    Cplx4 r; r.a=float4(H+ci(Dx),Dz+ci(hx)); r.b=float4(hz+ci(Dxx),Dzz+ci(Dxz)); o[ix]=dn4(r);
}

// radix-4 Stockham, 4 passes, one line per threadgroup, 64 threads
inline Cplx4 rot(Cplx4 v,float2 w){ return Cplx4{float4(cm(v.a.xy,w),cm(v.a.zw,w)),float4(cm(v.b.xy,w),cm(v.b.zw,w))}; }
inline Cplx4 add(Cplx4 x,Cplx4 y){ return Cplx4{x.a+y.a,x.b+y.b}; }
inline Cplx4 sub(Cplx4 x,Cplx4 y){ return Cplx4{x.a-y.a,x.b-y.b}; }
inline Cplx4 mi (Cplx4 x){ return Cplx4{float4(ci(x.a.xy),ci(x.a.zw)),float4(ci(x.b.xy),ci(x.b.zw))}; }

kernel void oceanFFT(device HCplx4* d [[buffer(0)]], constant uint& axis [[buffer(1)]],
                     threadgroup Cplx4* A [[threadgroup(0)]], threadgroup Cplx4* B [[threadgroup(1)]],
                     uint3 g [[threadgroup_position_in_grid]], uint t [[thread_index_in_threadgroup]]){
    uint base=g.z*N*N, line=g.y; uint st=axis==0?1:N, off=axis==0?line*N:line;
    for(uint i=0;i<4;i++){ uint n=t+i*64; A[n]=up4(d[base+off+n*st]); }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    uint Ns=1;
    for(uint p=0;p<4;p++){
        threadgroup Cplx4* S=(p&1)?B:A; threadgroup Cplx4* D=(p&1)?A:B;
        uint j=t, kk=j%Ns; float an=2*PI*float(kk)/float(Ns*4);
        Cplx4 v0=S[j],v1=S[j+64],v2=S[j+128],v3=S[j+192];
        float c1,s1=sincos(an,c1); float2 w1=float2(c1,s1), w2=cm(w1,w1), w3=cm(w2,w1);
        v1=rot(v1,w1); v2=rot(v2,w2); v3=rot(v3,w3);
        Cplx4 a=add(v0,v2),b=sub(v0,v2),c=add(v1,v3),e=mi(sub(v1,v3));
        uint q=(j/Ns)*Ns*4+kk;
        D[q]=add(a,c); D[q+Ns]=add(b,e); D[q+2*Ns]=sub(a,c); D[q+3*Ns]=sub(b,e);
        Ns*=4; threadgroup_barrier(mem_flags::mem_threadgroup);
    }
    for(uint i=0;i<4;i++){ uint n=t+i*64; d[base+off+n*st]=dn4(A[n]); }
}

kernel void oceanResolve(device const HCplx4* d [[buffer(0)]], constant FrameU& U [[buffer(1)]], constant float4& P [[buffer(2)]],
                         texture2d_array<float,access::write> disp [[texture(0)]], texture2d_array<float,access::write> slope [[texture(1)]],
                         texture2d_array<float,access::write> mom [[texture(2)]], texture2d_array<float> prev [[texture(3)]],
                         uint3 id [[thread_position_in_grid]]){
    Cplx4 v=up4(d[id.z*N*N+id.y*N+id.x]); float lam=U.sea.z;
    float h=v.a.x,Dx=v.a.y*lam,Dz=v.a.z*lam,hx=v.a.w,hz=v.b.x,Dxx=v.b.y*lam,Dzz=v.b.z*lam,Dxz=v.b.w*lam;
    float J=(1+Dxx)*(1+Dzz)-Dxz*Dxz;
    // whitecaps: born where the surface folds, then left behind to dissolve
    float f=prev.read(id.xy,id.z,0).w; float dt=P.x;
    float born=sat((U.foamThr[id.z]-J)*P.y);
    f=max(f*exp(-dt*(id.z==0?0.09:(id.z==1?0.16:0.42)))-dt*0.004,born); f=sat(f);
    disp.write(float4(Dx,h,Dz,J),id.xy,id.z);
    slope.write(float4(hx,hz,Dxx,Dzz),id.xy,id.z);
    float sx=hx/max(0.35,1+Dxx), sz=hz/max(0.35,1+Dzz);
    mom.write(float4(sx*sx,sz*sz,sx*sz,f),id.xy,id.z);
}

// self-test: 4*std(h) summed over cascades should equal the requested Hs
kernel void oceanStats(texture2d_array<float> disp [[texture(0)]], device atomic_float* o [[buffer(0)]], uint3 id [[thread_position_in_grid]]){
    float4 v=disp.read(id.xy,id.z,0); atomic_fetch_add_explicit(o+id.z,v.y*v.y/(256.0*256.0),memory_order_relaxed);
}

// height and slope of the sea directly under the lens, so a floating camera can ride it
kernel void oceanProbe(texture2d_array<float> disp [[texture(0)]], device float4* o [[buffer(0)]], constant FrameU& U [[buffer(1)]], uint id [[thread_position_in_grid]]){
    float h[3]; for(int p=0;p<3;p++){ float2 t=U.cam.xz+(p==1?float2(1.5,0):(p==2?float2(0,1.5):float2(0))); float2 q=t; float3 D=0; for(int k=0;k<4;k++){ D=0; for(int c=0;c<3;c++) D+=disp.sample(sRepeat,q/U.L[c],c,level(c==2?2:0)).xyz; q=t-D.xz; } h[p]=D.y; }
    o[0]=float4(h[0],(h[1]-h[0])/1.5,(h[2]-h[0])/1.5,0);
}

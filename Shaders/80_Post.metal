
// ───────── Film ─────────
struct PV { float4 pos [[position]]; float2 uv; float ev [[flat]]; float3 wb [[flat]]; };
inline float exposureOf(constant FrameU& U,texture2d<float> env){
    float L=lum(env.sample(sDome,float2(0.5,0.55),level(9)).rgb); 
    if(U.sand.w>5.5) { float e=dot(U.grid2.xyz,U.sun.xyz); return U.air.z*mix(420.0,9.0,smoothstep(-0.34,0.02,e)); }                                    // orbit: fixed daylight exposure
    float Ld=0.075; float x=max(L,2e-5)/Ld; return U.air.z*(0.30/Ld)*pow(x,x<1?-0.74:-0.92);
}
vertex PV postVS(uint v [[vertex_id]], constant FrameU& U [[buffer(0)]], constant float2& crop [[buffer(1)]], texture2d<float> env [[texture(0)]]){ float2 p=float2((v<<1)&2,v&2); PV o; o.pos=float4(p*2-1,0,1); o.uv=(float2(p.x,1-p.y)-0.5)*crop+0.5; o.ev=exposureOf(U,env); float3 a=max(env.sample(sDome,float2(0.5,0.6),level(8)).rgb,1e-6); float3 g=lum(a)/a; o.wb=pow(g/max(lum(g),1e-3),float3(U.vp.w)); return o; } // the camera balances to grey light, never to a sunset
kernel void bloomDown(texture2d<float> s [[texture(0)]], texture2d<float,access::write> o [[texture(1)]], texture2d<float> env [[texture(2)]], constant FrameU& U [[buffer(0)]], uint2 id [[thread_position_in_grid]]){
    float2 px=1/float2(o.get_width(),o.get_height()); float2 uv=min((float2(id)+0.5)*px*U.vp.xy,U.vp.xy-1.0/float2(s.get_width(),s.get_height())); float ev=exposureOf(U,env); float3 c=0; float w=0;
    for(int k=0;k<4;k++){ float2 q=min(uv+(float2(k&1,k>>1)-0.5)*px*U.vp.xy*0.5,U.vp.xy-0.75/float2(s.get_width(),s.get_height())); float3 s3=min(s.sample(sLinear,q,level(0)).rgb*ev,40.0); float ww=1/(1+lum(s3)*0.15); c+=s3*ww; w+=ww; }
    o.write(float4(c/w,1),id);
}
inline float3 agx(float3 v){
    const float3x3 M=float3x3(float3(0.842479062253094,0.0423282422610123,0.0423756549057051),float3(0.0784335999999992,0.878468636469772,0.0784336),float3(0.0792237451477643,0.0791661274605434,0.879142973793104));
    const float3x3 I=float3x3(float3(1.19687900512017,-0.0528968517574562,-0.0529716355144438),float3(-0.0980208811401368,1.15190312990417,-0.0980434501171241),float3(-0.0990297440797205,-0.0989611768448433,1.15107367264116));
    v=M*max(v,1e-10); v=clamp(log2(v),-12.47393,4.026069); v=(v+12.47393)/(4.026069+12.47393); float3 x2=v*v,x4=x2*x2;
    v=15.5*x4*x2-40.14*x4*v+31.96*x4-6.868*x2*v+0.4298*x2+0.1191*v-0.00232;
    return I*v;
}
inline float3 cubicS(texture2d<float> t,float2 uv,float lv){ float2 sz=float2(t.get_width(uint(lv)),t.get_height(uint(lv))); float2 p=uv*sz-0.5,f=fract(p); p=floor(p); float2 w0=(1-f)*(1-f)*(1-f)/6,w1=(4-6*f*f+3*f*f*f)/6,w3=f*f*f/6,w2=1-w0-w1-w3; float2 g0=w0+w1,g1=w2+w3; float2 h0=(p-1+w1/g0+0.5)/sz,h1=(p+1+w3/g1+0.5)/sz;
    return (t.sample(sLinear,float2(h0.x,h0.y),level(lv)).rgb*g0.x+t.sample(sLinear,float2(h1.x,h0.y),level(lv)).rgb*g1.x)*g0.y+(t.sample(sLinear,float2(h0.x,h1.y),level(lv)).rgb*g0.x+t.sample(sLinear,float2(h1.x,h1.y),level(lv)).rgb*g1.x)*g1.y; }
// all the glow, folded once at low resolution so the full-size pass needs a single tap
kernel void bloomMix(texture2d<float> b [[texture(0)]], texture2d<float,access::write> o [[texture(1)]], uint2 id [[thread_position_in_grid]]){
    float2 uv=(float2(id)+0.5)/float2(o.get_width(),o.get_height()); o.write(float4(cubicS(b,uv,1)*0.30+cubicS(b,uv,2)*0.26+cubicS(b,uv,3)*0.20+cubicS(b,uv,4)*0.14+cubicS(b,uv,5)*0.10,1),id);
}
inline float3 grade(float3 c,constant FrameU& U){ c=max(agx(c),0.0); c=pow(c,U.look.w); float l=lum(c); c=max(l+(c-l)*U.look.z,0.0); c=saturate(c*1.07); c=mix(c,c*c*(3-2*c),0.32); return c; }
fragment float4 postFS(PV i [[stage_in]], constant FrameU& U [[buffer(0)]], texture2d<float> hdr [[texture(0)]], texture2d<float> bloom [[texture(1)]]){
    float2 rs=float2(hdr.get_width(),hdr.get_height()); float2 px=1/rs; float2 uv=i.uv;
    // Catmull-Rom in 5 taps, tone-weighted so glitter does not ring
    float2 lo=0.5*px,hi=U.vp.xy-0.5*px; float2 p=uv*U.vp.xy*rs,b=floor(p-0.5)+0.5,f=p-b; float2 w0=f*(-0.5+f*(1-0.5*f)),w1=1+f*f*(-2.5+1.5*f),w2=f*(0.5+f*(2-1.5*f)),w3=f*f*(-0.5+0.5*f); float2 w12=w1+w2,t0=(b-1)*px,t3=(b+2)*px,t12=(b+w2/w12)*px;
    float3 c=0; float ws=0; float2 u[5]={float2(t12.x,t0.y),float2(t0.x,t12.y),t12,float2(t3.x,t12.y),float2(t12.x,t3.y)}; float w[5]={w12.x*w0.y,w0.x*w12.y,w12.x*w12.y,w3.x*w12.y,w12.x*w3.y};
    for(int k=0;k<5;k++){ float3 s=hdr.sample(sLinear,clamp(u[k],lo,hi),level(0)).rgb*i.ev; s=s/(1+lum(s)); c+=s*w[k]; ws+=w[k]; } c=max(c/ws,0.0);
    { // contrast-adaptive sharpen: restores the bite that display scaling takes away
      float2 e=px*0.9; float2 m=uv*U.vp.xy; float3 nb=0; float mn=1,mx=0; const float2 o4[4]={float2(-1,0),float2(1,0),float2(0,-1),float2(0,1)}; for(int k=0;k<4;k++){ float3 s=hdr.sample(sLinear,clamp(m+o4[k]*e,lo,hi),level(0)).rgb*i.ev; s=s/(1+lum(s)); nb+=s; float l=lum(s); mn=min(mn,l); mx=max(mx,l); }
      float l=lum(c); mn=min(mn,l); mx=max(mx,l); float amt=sqrt(saturate(min(mn,1-mx)/max(mx,1e-3)))*0.62; c=max(c+(c-nb*0.25)*amt,0.0); }
    c=c/max(1-lum(c),0.02);
    float3 bl=bloom.sample(sLinear,uv,level(0)).rgb*i.wb; c*=i.wb; c=mix(c,bl,0.055+0.05*U.cloud2.w);
    if(U.cloud2.w>0.06&&U.sand.w!=4&&U.sand.w!=6){ // rain, near and far, slanted by the wind
        float asp=U.res.z/U.res.w; float down=U.sand.w==2?0.0:1.0; float lean=dot(U.wind.xy,float2(-sin(U.fwd.w),cos(U.fwd.w)))*min(U.wind.z,30.0)*0.018; float r=0; float t=U.cam.w;
        if(down>0) for(int k=0;k<3;k++){ float z=1.0+k*0.9; float2 q=float2((uv.x-0.5)*asp+uv.y*-lean,uv.y)*z; q.x*=95; int col=int(floor(q.x)); float h=hash21(int2(col,k*31+7)); float sp=2.6+h*0.9; float y=q.y*1.25-t*sp+h*17; int cell=int(floor(y)); float2 h2=hash22(int2(col*7+k,cell)); float fy=fract(y),fx=abs(fract(q.x)-0.2-0.6*h2.x); float len=0.10+0.12*h2.y; float on=step(1-0.55*U.cloud2.w,hash21(int2(cell,col+k*91))); r+=on*smoothstep(0.10,0.0,fx)*smoothstep(0.0,len*0.7,fy)*smoothstep(len,len*0.7,fy)*(0.55/z); }
        c=mix(c,bl*1.15+0.05,saturate(r)*0.34*saturate(U.cloud2.w*1.6)); }
    float2 v=(uv-0.5)*float2(1.0,0.82); c*=1-U.look.x*smoothstep(0.12,0.62,dot(v,v)*1.7);
    c=grade(c,U); float n=ign(i.pos.xy)+ign(i.pos.yx+31.7)-1; float gr=(hash21(int2(i.pos.xy)+int(U.tick.y%64)*int2(17,59))-0.5)*U.look.y; c+=n/255.0+gr*(1-0.6*lum(c)); return float4(c,1);
}

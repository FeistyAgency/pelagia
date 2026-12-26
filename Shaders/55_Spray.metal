
// ───────── Spray ─────────
// Drops and mist thrown up where the surf is breaking right now. Each point lives a second or so on a ballistic arc, riding shoreward with the front that threw it.
struct PS { float4 pos [[position]]; float size [[point_size]]; float3 col; float a; float soft; };
vertex PS sprayVS(uint i [[vertex_id]], constant FrameU& U [[buffer(0)]], texture2d<float> swe [[texture(0)]], texture2d<float> sfo [[texture(1)]], texture2d<float> env [[texture(2)]], texture2d<float> tr [[texture(3)]], texture2d<float> shadow [[texture(4)]]){
    PS o; o.pos=float4(0,0,-1,1); o.size=1; o.col=0; o.a=0; o.soft=0;
    float h0=hash21(int2(i,5)); bool mist=(i%5)==0; float T=mist?1.9+h0:0.75+0.75*h0; float cyc=U.cam.w/T+h0*13.0; float f=fract(cyc); float3 h=hash33(int3(int(i),int(floor(cyc)),3)); float2 g=hash22(int2(int(i)+91,int(floor(cyc))));
    float r=3.0+135.0*pow(h.x,1.35); float a=U.fwd.w+(h.y*2-1)*(U.grid.w+0.02); float2 q=U.cam.xz+r*float2(cos(a),sin(a)); float tau=f*T;
    float4 s0=swe.sample(sSwe,sweUV(U,q),level(0)); if(s0.w<0.08) return o; float cel=sqrt(G*min(s0.w,3.0));
    q.x-=cel*tau*0.85; q+=U.wind.xy*U.wind.z*tau*(mist?0.35:0.12); float4 s=swe.sample(sSwe,sweUV(U,q),level(0)); float fx=sfo.sample(sSwe,sweUV(U,q),level(0)).x; float on=smoothstep(0.35,0.80,fx)*smoothstep(0.01,0.14,s.y+0.10*U.wind.z/20); if(on<0.02) return o;
    float amp=min(1.6,0.45+0.55*s.w); float v0=(mist?0.9:1.2+3.4*h.z*h.z)*amp; float y=s.x+0.05+(mist?0.25*amp+0.5*tau:v0*tau-0.5*G*tau*tau); if(!mist&&y<s.x) return o;
    float3 P=float3(q.x-(g.x-0.35)*1.1*tau,y,q.y+(g.y-0.5)*1.4*tau); float3 d=P-U.cam.xyz; float dist=length(d); o.pos=U.viewProj*float4(d,1);
    float px=U.res.x/(2*U.right.w)/dist; float w=(mist?0.45+0.7*g.x:0.014+0.050*g.y*g.y)*px*(mist?0.6+f:1.0); float c=mist?0.085:0.95; o.size=clamp(w,1.25,mist?160.0:9.0); if(!mist) c*=min(1.0,sq(w/1.25)*1.6); o.soft=mist?1:0; o.a=c*on*(mist?sin(f*PI):1-f*f);
    float cs=shadow.sample(sLinear,(q-U.cam.xz)/48000.0+0.5,level(0)).x*U.vp.z; float3 V=-d/dist; float3 Ea=env.sample(sDome,float2(0.5,0.6),level(8)).rgb*PI; float3 Es=lowSun(lightAt(tr,U.sun.xyz,0),U.sun.y)*U.sun.w*cs+lowMoon(lightAt(tr,U.moon.xyz,0))*U.moon.w*cs; float fwd=pow(saturate(dot(-V,U.sun.xyz)),5.0);
    o.col=0.80/PI*(Ea+Es*(0.55+2.0*fwd)); return o;
}
fragment float4 sprayFS(PS i [[stage_in]], float2 c [[point_coord]]){ float r=length(c-0.5)*2; float a=i.a*(i.soft>0.5?exp(-r*r*3.2)*saturate(1.25-r*1.25):smoothstep(1.0,0.45,r)); return float4(i.col*a,a); }

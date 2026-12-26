
struct WV { float4 pos [[position]]; float3 w; float2 q; float hgt; float dist; float near; };

inline float2 gridPoint(uint vid,constant FrameU& U,thread float& spacing){
    uint cols=uint(U.grid2.x),rows=uint(U.grid2.y); uint c=vid%(cols+1),r=vid/(cols+1);
    float u=float(c)/cols,v=float(r)/rows;
    if(U.grid.x<0.5){ float rad,dr; if(U.swe.w>0.5){ const float s=0.82,R1=340; if(v<s){ float t=v/s; rad=U.grid.y+(R1-U.grid.y)*pow(t,1.7); dr=1.7*R1*pow(max(t,0.02),0.7)/(rows*s); } else { float t=(v-s)/(1-s); rad=R1*pow(U.grid.z/R1,t); dr=rad*log(U.grid.z/R1)/(rows*(1-s)); } }
        else { rad=U.grid.y*pow(U.grid.z/U.grid.y,v); dr=rad*log(U.grid.z/U.grid.y)/rows; } float a=U.fwd.w+(u*2-1)*U.grid.w;
        spacing=max(dr,rad*2*U.grid.w/cols*0.6); return U.cam.xz+rad*float2(cos(a),sin(a)); }
    spacing=2*max(U.grid.y/cols,U.grid.z/rows);
    float2 l=float2((v*2-1)*U.grid.z,(u*2-1)*U.grid.y); float ch=cos(U.fwd.w),sh=sin(U.fwd.w);
    return U.grid2.zw+float2(l.x*ch-l.y*sh,l.x*sh+l.y*ch);
}
inline float curveDrop(float2 d){ return dot(d,d)/(2*7.4e6); }
constexpr sampler sSwe(filter::linear,s_address::clamp_to_edge,t_address::repeat);
inline float2 sweUV(constant FrameU& U,float2 p){ return (p-U.swe.xy)/(U.swe2.xy*U.swe.z); }
inline float nearBlend(constant FrameU& U,float2 p){ return U.swe.w*(1-smoothstep(U.swe2.z+4,U.swe.x+U.swe2.x*U.swe.z-3,p.x)); }

// The last degree of sun is scattered through so much air that surfaces read as warm, not red; a low moon still looks silver to the eye.
inline float3 lowSun(float3 E,float y){ return mix(E,lum(E)*float3(1.34,0.92,0.72),0.80*smoothstep(0.13,0.0,y)); }
inline float3 lowMoon(float3 E){ return mix(E,lum(E)*float3(0.90,0.98,1.16),0.85); }
inline float2 rotq(float2 p,float a){ float c=cos(a),s=sin(a); return float2(c*p.x-s*p.y,s*p.x+c*p.y); }
// Whitewater is a boiling heap: billows that ride with the flow and churn in place.
inline float boil1(texture3d<float> n,float2 p,float t,float fp){ float l=log2(max(fp,1e-4)*128); return n.sample(sRepeat,float3(p/5.3,t*0.085),level(max(0.0,l-2.4))).z*0.58+n.sample(sRepeat,float3(rotq(p,1.1)/2.3+0.3,t*0.16),level(max(0.0,l-1.2))).z*0.42; }
inline float boilH(texture3d<float> n,float2 q,float4 av,float t,float fp){ float pa=fract(t/7.0); float w=1-abs(2*pa-1); return mix(boil1(n,q-av.zw+3.1,t,fp),boil1(n,q-av.xy,t,fp),smoothstep(0.25,0.75,w)); }
vertex WV waterVS(uint vid [[vertex_id]], constant FrameU& U [[buffer(0)]], texture2d_array<float> disp [[texture(0)]], texture2d<float> swe [[texture(1)]], texture2d<float> sfo [[texture(2)]], texture2d<float> suv [[texture(3)]], texture3d<float> nz [[texture(4)]]){
    float sp; float2 q=gridPoint(vid,U,sp); float2 rel=q-U.cam.xz; float dist=length(rel);
    float nb=nearBlend(U,q); float3 D=0; float3 Df=0;
    for(int c=0;c<4;c++){ float tex=U.L[c]/256.0; float lod=log2(max(1.0,sp/tex)); float fade=(1-smoothstep(3.0,5.0,lod))*(1-smoothstep(1.0,4.0,dist/(150.0*max(U.cam.y-U.sea.x,1.0)))*(U.swe.w>0.5?1.0:0.0))*(1-smoothstep(1800.0,5200.0,dist)*0.8); if(fade<=0) continue;
        float3 v=disp.sample(sRepeat,q/U.L[c],c,level(lod)).xyz*fade; if(c<2) D+=v; else Df+=v; }
    WV o; float3 P; 
    if(nb>0){ float4 s=swe.sample(sSwe,sweUV(U,q),level(clamp(log2(sp/U.swe.z)-0.3,0.0,3.0))); float sh=smoothstep(0.1,1.6,s.w);
        float lip=clamp(-0.0+s.y*2.2,0.0,1.0)*saturate(s.w)*0.9;                       // shoreward face leans over as it steepens
        float3 near=float3(q.x-lip*max(0.0,s.x-U.sea.x)*0.35,s.x+(D.y*0+Df.y)*sh*0.8,q.y);
        near.xz+=Df.xz*sh*0.7;
        float3 far=float3(q.x+D.x+Df.x,U.sea.x+D.y+Df.y,q.y+D.z+Df.z); P=mix(far,near,nb); o.hgt=mix(D.y+Df.y,s.x-U.sea.x,nb);
        float fx=sfo.sample(sSwe,sweUV(U,q),level(0)).x; if(fx>0.02&&dist<160){ float4 av=suv.sample(sSwe,sweUV(U,q),level(0)); near.y+=fx*(boilH(nz,q,av,U.cam.w,sp)-0.42)*min(0.85,0.16+0.42*s.w)*(1-smoothstep(70.0,160.0,dist)); P=mix(far,near,nb); }
        if(s.w<0.004&&nb>0.99) P.y=s.x-0.02;
    } else { P=float3(q.x+D.x+Df.x,U.sea.x+D.y+Df.y,q.y+D.z+Df.z); o.hgt=D.y+Df.y; }
    P.y-=curveDrop(rel);
    o.w=P; o.q=q; o.dist=dist; o.near=nb; o.pos=U.viewProj*float4(P-U.cam.xyz,1); return o;
}

// Gusts ride an integrated wind distance, never wind*time, so a shifting breeze can't make the pattern leap.
inline float gustField(constant FrameU& U,texture2d<float> t,float2 q){
    float2 m=q-U.cam.xz; float2 a=float2(dot(m,U.wind.xy),dot(m,float2(-U.wind.y,U.wind.x)))+float2(dot(U.cam.xz,U.wind.xy)-U.drift.x,0);
    float g=t.sample(sRepeat,a/float2(2100,1000)).b*0.55+t.sample(sRepeat,a/float2(570,240)+0.31).b*0.45; return saturate((g-0.5)*1.25+0.5);
}
inline float3 envS(texture2d<float> env,float3 d,float lod){ return env.sample(sDome,domeUV(d),level(lod)).rgb; }
inline float3 airFog(constant FrameU& U,texture2d<float> env,float3 col,float3 dir,float dist){
    float km=dist*0.001; float3 be=RAY*1.1+MIE_S*U.air.x*0.8; float3 T=exp(-be*km); float Tf=exp(-(U.air.y*U.air.y*7.0+U.air.y*0.5+U.cloud2.w*0.22)*km); float3 hf=envS(env,normalize(float3(dir.x,0.22,dir.z)),3.5);
    float3 h=envS(env,normalize(float3(dir.x,0.02,dir.z)),2.0); return (col*T+h*(1-T))*Tf+hf*(1-Tf);
}
// Gaussian slope statistics → mean slope of the facets this viewer can actually see
inline float visSlope(float a,float s){ float x=clamp(a/s,-4.0,4.0); if(a/s>4.0) return s*s/a; float ph=exp(-0.5*x*x)*0.39894; float cdf=0.5*(1+tanh(x*0.8+0.075*x*x*x)); return s*s*cdf/max(a*cdf+s*ph,1e-5); }

inline float3 sunGlint(float3 E,float3 L,float3 V,float2 sm,float3 vr,float cosv){
    if(L.y<-0.03) return 0; float3 H=normalize(L+V); float2 ds=-H.xz/H.y-sm;
    float det=max(vr.x*vr.y-vr.z*vr.z,1e-12); float q=(ds.x*ds.x*vr.y-2*ds.x*ds.y*vr.z+ds.y*ds.y*vr.x)/det;
    float p=exp(-0.5*min(q,60.0))/(2*PI*sqrt(det)); float F=0.02+0.98*pow(1-saturate(dot(V,H)),5.0);
    float hy2=H.y*H.y; return E*F*p/(4*hy2*hy2*max(cosv,0.045));
}

fragment float4 waterFS(WV i [[stage_in]], constant FrameU& U [[buffer(0)]],
    texture2d_array<float> slope [[texture(0)]], texture2d_array<float> mom [[texture(1)]], texture2d<float> env [[texture(2)]], texture2d<float> tr [[texture(3)]],
    texture2d<float> foamT [[texture(4)]], texture2d<float> shadow [[texture(5)]], texture2d<float> swe [[texture(6)]], texture2d<float> sfoam [[texture(7)]], texture2d<float> suv [[texture(8)]], texture2d<float> bed [[texture(9)]], texture3d<float> nz [[texture(10)]]){
    float3 V=normalize(U.cam.xyz-i.w); float2 q=i.q; float nb=i.near;
    float gust=gustField(U,foamT,q); float gm=mix(1.0,mix(0.45,1.45,smoothstep(0.25,0.75,gust)),0.85);
    float shal=1; float4 sw=0;
    if(nb>0){ sw=swe.sample(sSwe,sweUV(U,q),level(0)); shal=smoothstep(0.02,1.2,sw.w); if(nb>0.99&&sw.w<0.0025) return float4(0); }
    float3 ft1=0,ft2=0; float2 qf=q; bool fo=U.wind.z>3.5; if(fo&&i.dist<500&&nb<1){ ft1=foamT.sample(sAniso,q/7.3).rgb; ft2=foamT.sample(sAniso,rotq(q,0.9)/23.7).rgb; qf+=(float2(ft1.b+ft1.r*0.6,ft2.b+ft2.r*0.6)-0.8)*3.4*(1-nb); }
    float2 dqx=dfdx(q),dqy=dfdy(q); float fpx=max(length(dqx),length(dqy));
    float2 sl=0; float3 vr=0; float dsum=0; float foamF=0; float wgt[4]={1,1,1,1}; wgt[2]=mix(1.0,gm,0.45); wgt[3]=gm;
    for(int c=0;c<4;c++){ float2 uv=q/U.L[c]; if(fpx>U.L[c]*1.6){ float hv=U.mssv[c]*0.5*wgt[c]*wgt[c]*(nb>0?mix(1.0,c<2?0.0:shal*0.64,nb):1.0); vr.xy+=hv; if(fo&&(c==1||c==2)) foamF+=mom.sample(sRepeat,uv,c,level(8)).w; continue; }
        float4 s=slope.sample(sAniso,uv,c); float4 m=mom.sample(sAniso,uv,c);
        float k=wgt[c]; if(nb>0) k*=mix(1.0,c<2?0.0:(c==3?smoothstep(0.01,0.30,sw.w)*0.95:shal*0.85),nb);
        float2 ss=float2(s.x/max(0.4,1+s.z),s.y/max(0.4,1+s.w))*k; sl+=ss; dsum+=(s.z+s.w)*k;
        vr+=max(float3(m.x*k*k-ss.x*ss.x,m.y*k*k-ss.y*ss.y,0),0.0); vr.z+=m.z*k*k-ss.x*ss.y;
        if(fo) foamF+=(qf.x==q.x?m.w:mom.sample(sRepeat,qf/U.L[c],c,level(clamp(log2(i.dist/(c==1?300.0:60.0)),0.0,6.0))).w)*float(c==1||c==2)*(c==0?1.0:(c==1?1.0:0.65))*(nb>0?mix(1.0,c<2?0.0:0.3,nb):1.0); }
    if(nb>0) sl+=sw.yz*nb;
    if(U.cloud2.w>0.02){ float2 rp=q*3.1; int2 rc=int2(floor(rp)); float2 r=hash22(rc+int(U.cam.w*7)*31)-0.5; sl+=r*0.16*U.cloud2.w*exp(-i.dist/25); vr.xy+=0.006*U.cloud2.w; }
    float res=U.sea.w*mix(0.35,1.6,gust)*mix(1.0,shal,nb); vr.xy+=res+3e-5; float vmax=min(vr.x,vr.y)*0.92; vr.z=clamp(vr.z,-vmax,vmax);

    float3 nu=float3(-sl.x,1,-sl.y); float3 n=normalize(nu);
    float2 vh=normalize(V.xz+1e-5); float vl=max(length(V.xz),1e-3);
    float s2=max(dot(vh,float2(vr.x*vh.x+vr.z*vh.y,vr.z*vh.x+vr.y*vh.y)),1e-6); float sg=sqrt(s2);
    float a=dot(V,nu)/vl; float2 se=sl-vh*visSlope(max(a,-2*sg),sg);
    float3 ne=normalize(float3(-se.x,1,-se.y)); float cv=max(dot(V,ne),0.012);
    float F=0.02+0.98*pow(1-cv,5*exp(-2.2*sg))/(1+18*pow(sg,1.5));
    float3 R=reflect(-V,ne); float below=smoothstep(0.03,-0.30,R.y); R.y=0.5*(R.y+sqrt(R.y*R.y+0.0016+0.02*s2))+0.006; R=normalize(R);
    float lod=clamp(log2(1+sg*26)+0.0,0.0,5.0); float3 refl=envS(env,R,lod);

    float2 suvv=(i.w.xz-U.cam.xz)/48000.0+0.5; float cs=shadow.sample(sLinear,suvv).x*U.vp.z;
    float3 Es=lowSun(lightAt(tr,U.sun.xyz,0.0),U.sun.y)*U.sun.w*cs, Em=lowMoon(lightAt(tr,U.moon.xyz,0.0))*U.moon.w*cs;
    float3 Ea=(envS(env,float3(0,1,0),5.0)*0.62+env.sample(sDome,float2(0.5,0.6),level(8)).rgb*0.38)*PI;
    float3 Ed=Es*max(U.sun.y,0.0)+Em*max(U.moon.y,0.0)+Ea;

    // light coming back up out of the water
    float3 ab=U.absorb.rgb,bb=U.scatter.rgb; { float ae=smoothstep(8.0,30.0,U.wind.z); bb+=ae*float3(0.007,0.0135,0.0125)*(0.5+gust); } float turb=0; float4 sf=0;
    if(nb>0){ sf=sfoam.sample(sSwe,sweUV(U,q),level(0)); turb=nb*saturate(sf.w*0.9+exp(-max(sw.w,0.0)*0.8)*0.10); ab+=turb*float3(0.10,0.07,0.09); bb+=turb*float3(0.12,0.125,0.105); float silt=nb*U.absorb.w*(0.10+0.55*exp(-max(sw.w,0.0)*0.75)+0.8*sf.w)*mix(0.45,1.55,smoothstep(0.3,0.7,foamT.sample(sRepeat,(q+float2(U.cam.w*0.05,U.cam.w*0.16))/53.0).b*0.6+foamT.sample(sRepeat,rotq(q,1.3)/23.0).b*0.4)); bb+=silt*float3(0.080,0.079,0.060); ab+=silt*float3(0.030,0.034,0.066); }
    float3 body=Ed/PI*0.33*bb/(ab+bb);
    float cosw=sqrt(1-(1-V.y*V.y)/1.777); 
    float3 up=body;
    if(nb>0){ float d=max(sw.w,0.0); float3 kd=(ab+bb); float path=d*(1/max(cosw,0.3)+1.15); float3 T=exp(-kd*path);
        // caustics: focus from the curvature of the surface up-light
        float2 rq=q-V.xz/max(V.y,0.25)*d*0.55; float ca=1; float cw=smoothstep(0.03,0.3,d)*exp(-d*0.25)*saturate(U.sun.y*4)*exp(-i.dist/420)*(1-U.cloud2.w)*cs;
        if(cw>0.02){ float2 t2=slope.sample(sRepeat,rq/U.L.z,2,level(0)).zw,t3=slope.sample(sRepeat,rq/U.L.w,3,level(1.0+d*0.4)).zw,t4=slope.sample(sRepeat,rotq(rq,0.72)/(U.L.w*1.63)+0.37,3,level(0.6+d*0.4)).zw; float lap=(t2.x+t2.y)*1.6+(t3.x+t3.y+t4.x+t4.y)*2.9*(0.5+gust); ca=mix(1.0,1/max(0.20,1+lap*0.25*min(d+0.3,3.0)*1.5),cw); }
        float bn=foamT.sample(sRepeat,rq/float2(61,83)).b*0.6+foamT.sample(sRepeat,rq.yx/float2(23,29)).b*0.4; float3 sandA=U.sand.rgb*mix(0.66,0.90,bn);
        float3 floorL=sandA/PI*(Es*max(U.sun.y,0.0)*ca+Em*max(U.moon.y,0.0)+Ea); up=mix(body,floorL*T+body*(1-exp(-kd*path)),nb); }
    // sunlight pushed through the thin crest
    float hh=max(0.0,i.hgt)/(0.35+0.55*U.sea.y); float tw=pow(saturate(dot(normalize(float3(U.sun.x,0,U.sun.z)),-V)),3.0)*pow(saturate(0.62-0.5*dot(U.sun.xyz,n)),2.0);
    float3 sssC=pow(bb/(ab*0.35+bb),float3(0.65)); float thin=saturate(-dsum*0.55+0.25);
    up+=sssC*Es*U.scatter.w*(hh*(0.25+thin)*tw*1.1+0.045*pow(saturate(dot(V,n)),2.0)*saturate(hh)*(0.2+saturate(U.sun.y)));

    float3 seaR=up*0.9+body*0.4; refl=mix(refl,seaR,below*0.75);
    float cosv=max(dot(V,n),0.06); float3 spec=sunGlint(Es,U.sun.xyz,V,sl,vr,cosv)+sunGlint(Em,U.moon.xyz,V,sl,vr,cosv);
    spec*=smoothstep(-0.02,0.03,max(U.sun.y,U.moon.y)+0.01);
    float3 col=refl*F+up*(1-F)+spec;

    // foam
    float wstreak=0; float2 wq=float2(dot(q,U.wind.xy),dot(q,float2(-U.wind.y,U.wind.x)));
    if(U.wind.z>9){ wstreak=smoothstep(0.52,0.80,vnoise(wq/float2(75,3.4)))*smoothstep(0.35,0.7,vnoise(wq/float2(210,31)))*smoothstep(9.0,24.0,U.wind.z)*0.42; }
    float fa=saturate(foamF); fa=max(fa,wstreak*(0.5+0.5*gust));
    float cover=0, thick=0, fao=1;    if(fa>0.004){ float3 t1=ft1,t2=ft2; float t=mix(t1.r,t2.r,0.45);
        float far=smoothstep(60.0,420.0,i.dist); float fc=min(fa*0.80,0.50+0.22*t1.b); float soft=mix(0.22,0.4,far); float lace=smoothstep(1-fc-soft*0.55,1-fc+soft,t*0.92+fa*0.16); float froth=saturate(t1.r*0.55+t2.g*0.35+t2.b*0.25-0.10); cover=mix(lace*saturate(fa*2.6),saturate(fa*1.15)*mix(1.0,0.55+0.5*froth,smoothstep(0.5,1.0,fa)),far); thick=saturate(fa*1.2-0.15)*mix(0.15,1.0,froth*froth); }
    if(nb>0){ if(max(sf.x,sf.y)>0.004||sw.w<3.0){ float4 av=suv.sample(sSwe,sweUV(U,q),level(0)); float T=7.0; float pa=fract(U.cam.w/T); float wa=1-abs(2*pa-1);
        float2 ja=float2(floor(U.cam.w/T)*0.37,0.21),jb=float2(floor(U.cam.w/T+0.5)*0.53,0.67);
        float2 pA=q-av.xy,pB=q-av.zw; float4 fa1=foamT.sample(sAniso,pA/6.3+ja),fb1=foamT.sample(sAniso,pB/6.3+jb),fa2=foamT.sample(sAniso,rotq(pA,1.1)/17.3+jb),fb2=foamT.sample(sAniso,rotq(pB,1.1)/17.3+ja);
        float4 fA=fa1*0.55+fa2*0.45,fB=fb1*0.55+fb2*0.45; float var=foamT.sample(sRepeat,q/97.0).b; float4 ft=mix(fB,fA,wa); ft.r=saturate((ft.r-0.46)*mix(1.55,1.30,abs(2*wa-1))+0.5);
        float am=saturate(max(sf.x*1.15,sf.y*mix(0.40,1.04,smoothstep(0.28,0.68,var)))); float var2=foamT.sample(sRepeat,rotq(q,0.8)/41.0).b; am=max(am,0.46*smoothstep(0.35,1.4,U.sea.y)*smoothstep(0.40,0.68,var*0.5+var2*0.5)*exp(-max(sw.w,0.0)*0.45)*(0.75+0.25*sin(U.cam.w*0.11+var*9)));   // yesterday's foam, still drifting in the shallows
        float edge=smoothstep(0.09,0.012,sw.w)*smoothstep(0.0025,0.008,sw.w)*0.80; am=max(am,edge*saturate(sf.y*3+0.55)*smoothstep(0.25,0.6,foamT.sample(sRepeat,q/19.0).b+sf.y));
        float aa=clamp(fpx*0.35,0.0,0.30); float soft=0.10+aa; float lace=smoothstep(1-am-soft,1-am+soft,ft.r)*saturate(am*3.2); float film=mix(0.60,0.96,smoothstep(0.0,0.45,ft.r-(1-am)+0.10*ft.g));   // edges are one bubble deep and let the water through
        float cv2=lace*film; float hv=0,pile=0; if(sf.x>0.015){ hv=boilH(nz,q,av,U.cam.w,fpx); if(i.dist<45){ float cf=1-smoothstep(18.0,45.0,i.dist); float3 d3=float3(rotq(pA,0.4)/0.62,U.cam.w*0.45); hv+=cf*((nz.sample(sRepeat,d3).z-0.5)*0.34); } pile=smoothstep(0.02,0.30,sf.x*1.25+(hv-0.5)*0.75-0.22); float afar=smoothstep(45.0,130.0,i.dist); float torn=smoothstep(0.10,0.62,ft.r*0.75+(sf.x-0.45)*1.1); cv2=max(cv2,pile*mix(1.0,torn,afar)); fao=mix(1.0,mix(0.70,1.04,saturate(ft.r*0.7+fa2.b*0.5-0.1)*smoothstep(0.1,0.8,sf.x+0.25)),afar*pile); } cover=mix(cover,cv2,nb); thick=mix(thick,max(pile,saturate(am*0.75)*film),nb);
        if(pile>0.02&&i.dist<260){ float e=max(0.05,fpx*1.2); float hx=boilH(nz,q+float2(e,0),av,U.cam.w,fpx),hz=boilH(nz,q+float2(0,e),av,U.cam.w,fpx),h0=boilH(nz,q,av,U.cam.w,fpx); float2 g=clamp(float2(hx-h0,hz-h0)/e*0.62,-1.5,1.5)*pile; if(i.dist<45){ float gx=dfdx(hv-h0),gy=dfdy(hv-h0),dt_=dqx.x*dqy.y-dqx.y*dqy.x; if(abs(dt_)>1e-9) g+=clamp(float2(gx*dqy.y-gy*dqx.y,gy*dqx.x-gx*dqy.x)/dt_*0.20,-0.9,0.9)*pile; } n=normalize(n+float3(-g.x,0,-g.y)); fao*=mix(1.0,mix(0.52,1.08,smoothstep(0.20,0.68,hv)),pile*(1-smoothstep(60.0,240.0,i.dist)*0.50)); } } else { cover*=1-nb; thick*=1-nb; } }
    if(cover>0.002){ float3 fn=normalize(n+float3(0,0.45,0)); float nl=saturate(dot(fn,U.sun.xyz)*0.82+0.18*saturate(U.sun.y+0.2));
        float3 fE=Es*nl+Em*saturate(dot(fn,U.moon.xyz))+Ea*mix(0.72,1.0,saturate(hh*0.5+0.4))*(0.62+0.38*fn.y); fE*=mix(float3(0.42,0.50,0.52),float3(1),saturate((fao-0.4)/0.6))*max(1.0,fao); fE+=Ea*0.24*U.vp.w*fao; float tone=1; if(nb>0){ float2 q2=q/2.9; float bub=foamT.sample(sAniso,q2).a*0.45+foamT.sample(sAniso,rotq(q,0.6)/9.7).r*0.35+foamT.sample(sAniso,rotq(q,2.1)/0.83).b*0.20; tone=mix(1.0,mix(0.82,1.10,bub),nb*(1-smoothstep(60.0,200.0,i.dist)*0.5)); } float3 falb=mix(float3(0.60,0.64,0.64),float3(0.83,0.845,0.85),saturate(thick*1.3))*tone;
        if(fo) falb*=mix(1.0,mix(0.50,1.14,saturate(ft1.g*0.45+ft2.b*0.35+ft2.g*0.3)),1-nb); float bk=pow(saturate(dot(-V,U.sun.xyz)),6.0)*0.35; col=mix(col,falb/PI*(fE+Es*bk),cover*mix(0.72,0.97,saturate(thick*1.4))); }
    float alpha=1; if(nb>0.5) alpha=smoothstep(0.0025,0.02,sw.w);
    // spindrift and sea haze thicken low down in a gale
    col=airFog(U,env,col,-V,i.dist);
    return float4(col*alpha,alpha);
}

// ───────── Beach ─────────
struct SV { float4 pos [[position]]; float3 w; float dist; };
vertex SV sandVS(uint vid [[vertex_id]], constant FrameU& U [[buffer(0)]], texture2d<float> bed [[texture(0)]]){
    float sp; float2 q=gridPoint(vid,U,sp); q.x=min(q.x,U.swe.x+U.swe2.x*U.swe.z-45); float b=bed.sample(sSwe,sweUV(U,q),level(0)).x; if(q.x<U.swe.x) b+=0.018*(U.swe.x-q.x);
    SV o; o.w=float3(q.x,b,q.y); o.dist=length(q-U.cam.xz); o.pos=U.viewProj*float4(o.w-U.cam.xyz,1); return o;
}
fragment float4 sandFS(SV i [[stage_in]], constant FrameU& U [[buffer(0)]], texture2d<float> bed [[texture(0)]], texture2d<float> env [[texture(1)]], texture2d<float> tr [[texture(2)]], texture2d<float> sfoam [[texture(3)]], texture2d<float> shadow [[texture(4)]], texture2d<float> foamT [[texture(5)]], texture2d<float> swe [[texture(6)]]){
    float2 q=i.w.xz; float2 uv=sweUV(U,q); if(q.x>U.swe.x&&swe.sample(sSwe,uv,level(0)).w>0.03) return float4(0); float2 e=float2(1.0,0)/U.swe2.x,ez=float2(0,1.0/U.swe2.y);
    float bx=bed.sample(sSwe,uv+e,level(0)).x-bed.sample(sSwe,uv-e,level(0)).x, bz=bed.sample(sSwe,uv+ez,level(0)).x-bed.sample(sSwe,uv-ez,level(0)).x;
    float4 sf=sfoam.sample(sSwe,uv,level(0)); float wet=smoothstep(0.10,0.75,sf.z+(fbm2(q*1.3,3)-0.5)*0.45*step(0.02,sf.z))*step(U.swe.x,q.x); float damp=smoothstep(U.sea.x+1.55,U.sea.x+0.55,i.w.y+0.25*fbm2(q*float2(0.12,0.05),3)); wet=max(wet,damp*0.42);
    float3 V=normalize(U.cam.xyz-i.w); float nearf=exp(-i.dist/22); float2 rn=0;
    if(nearf>0.02){ float2 p=q*float2(1.0,0.75); float h0=fbm2(p*5.0,4),h1=fbm2((p+float2(0.03,0))*5.0,4),h2=fbm2((p+float2(0,0.03))*5.0,4); rn=float2(h1-h0,h2-h0)/0.03*0.030*(1-0.93*wet)*nearf; }
    float2 rp=float2(vnoise(q*float2(1.7,0.5)),vnoise(q*float2(1.6,0.55)+9))-0.5; rn+=rp*0.05*(1-0.85*wet);
    float3 n=normalize(float3(-bx/(2*U.swe.z)-rn.x,1,-bz/(2*U.swe.z)-rn.y));
    float cs=shadow.sample(sLinear,(q-U.cam.xz)/48000.0+0.5).x*U.vp.z; float3 Es=lowSun(lightAt(tr,U.sun.xyz,0),U.sun.y)*U.sun.w*cs,Em=lowMoon(lightAt(tr,U.moon.xyz,0))*U.moon.w*cs;
    float3 Ea=(envS(env,float3(0,1,0),5.0)*0.62+env.sample(sDome,float2(0.5,0.6),level(8)).rgb*0.38)*PI;
    float gr=hash21(int2(floor(q*170)))*0.5+hash21(int2(floor(q*61)))*0.5; float mott=fbm2(q*0.32,4)*0.6+fbm2(q*2.7,3)*0.4;
    float3 alb=U.sand.rgb*mix(0.80,1.12,mott)*mix(1.0,mix(0.86,1.14,gr),exp(-i.dist/14)); alb*=mix(float3(1),float3(0.40,0.385,0.37),wet);
    // wrack line: bits of weed and shell the last high tide left
    float wr=smoothstep(0.13,0.0,abs(i.w.y-1.62-0.22*fbm2(q*float2(0.05,0.11),3)+0.1))*smoothstep(0.56,0.72,vnoise(q*float2(3.0,2.2)))*0.6; alb*=1-0.55*wr;
    float3 col=alb/PI*(Es*saturate(dot(n,U.sun.xyz))+Em*saturate(dot(n,U.moon.xyz))+Ea*0.95);
    float gl=smoothstep(0.35,1.0,sf.z)*step(U.swe.x,q.x); if(gl>0){ float cv=saturate(dot(V,n)); float F=0.02+0.98*pow(1-cv,5.0); float3 R=reflect(-V,n); R.y=max(R.y,0.02); col=mix(col,envS(env,normalize(R),1.5),F*gl*0.85)+sunGlint(Es,U.sun.xyz,V,-n.xz/n.y,float3(0.004,0.004,0),max(cv,0.1))*gl*0.55; }
    if(sf.y>0.02&&q.x>U.swe.x){ float t=foamT.sample(sAniso,q/2.9).r; float f=smoothstep(1-sf.y*0.8,1-sf.y*0.8+0.2,t)*0.75; col=mix(col,0.78/PI*(Es*saturate(U.sun.y)+Ea),f); }
    return float4(airFog(U,env,col,-V,i.dist),1);
}

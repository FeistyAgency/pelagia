
// ───────── Beneath: looking up through Snell's window ─────────
inline float2 slopesAt(texture2d_array<float> sl,constant FrameU& U,float2 q,float lod){ float2 s=0; for(int c=0;c<4;c++) s+=sl.sample(sRepeat,q/U.L[c],c,level(lod+(c==3?1.0:0.0))).xy*(c==3?0.7:1.0); return s; }
inline float heightAt(texture2d_array<float> dp,constant FrameU& U,float2 q){ float h=U.sea.x; for(int c=0;c<3;c++) h+=dp.sample(sRepeat,q/U.L[c],c,level(1)).y; return h; }
inline float focusAt(texture2d_array<float> sl,constant FrameU& U,float2 q,float depth){
    float e=0.16+depth*0.02; float lap=0; for(int c=1;c<4;c++){ float L=U.L[c]; float lv=c==3?1.5:0.0; lap+=(sl.sample(sRepeat,(q+float2(e,0))/L,c,level(lv)).x-sl.sample(sRepeat,(q-float2(e,0))/L,c,level(lv)).x+sl.sample(sRepeat,(q+float2(0,e))/L,c,level(lv)).y-sl.sample(sRepeat,(q-float2(0,e))/L,c,level(lv)).y)*(c==3?0.5:1.0); }
    return 1/max(0.20,1+lap/(2*e)*min(depth,5.0)*0.25);
}
fragment float4 underFS(FV i [[stage_in]], constant FrameU& U [[buffer(0)]], texture2d_array<float> dp [[texture(0)]], texture2d_array<float> sl [[texture(1)]], texture2d<float> env [[texture(2)]], texture2d<float> tr [[texture(3)]], texture2d_array<float> mom [[texture(4)]], texture2d<float> foamT [[texture(5)]], texture2d_array<float> sv [[texture(6)]], texture2d<float> ca [[texture(7)]], texture2d<float> cb [[texture(8)]], texture2d<float> shadow [[texture(9)]]){
    float3 d=rayDir(U,i.uv),o=U.cam.xyz; float3 ab=U.absorb.rgb*0.72,bb=U.scatter.rgb*2.4; float3 K=ab+bb;
    float cs=shadow.sample(sLinear,float2(0.5)).x; float3 Es=lightAt(tr,U.sun.xyz,0)*U.sun.w*mix(0.12,1.0,cs),Em=lightAt(tr,U.moon.xyz,0)*U.moon.w*U.moonB.rgb*cs; bool day=U.sun.y>-0.02; float3 L=day?U.sun.xyz:U.moon.xyz; float3 El=day?Es:Em;
    float3 Ea=envS(env,float3(0,1,0),5.0)*PI; float3 lw=refract(-normalize(float3(L.x,max(L.y,0.05),L.z)),float3(0,1,0),1/1.333); float Fin=1-(0.02+0.98*pow(1-saturate(L.y),5.0));
    float depth=U.sea.x-o.y; float phase=phHG(dot(d,lw),0.72)*0.55+0.45/(4*PI); // looking against the light glows
    phase=phHG(dot(-d,lw)*-1.0,0.68)*0.6+0.4/(4*PI);
    float3 surf=0; float T=1e4; 
    if(d.y>0.015){ T=(U.sea.x-o.y)/d.y; float2 q=o.xz+d.xz*T; for(int k=0;k<4;k++){ float h=heightAt(dp,U,q); T=mix(T,(h-o.y)/d.y,0.7); q=o.xz+d.xz*T; }
        float lod=clamp(log2(T*U.right.w*2/U.res.x*256/12.0/max(d.y,0.05)),0.0,6.0); float2 s=slopesAt(sl,U,q,lod); float3 n=normalize(float3(s.x,-1,s.y)); 
        float c1=saturate(dot(-d,n)); float k=1-1.777*(1-c1*c1); float3 deep=(El*Fin*max(L.y,0.05)+Ea)/PI*0.33*bb/K*exp(-K*depth*0.6);
        if(k>0){ float3 r=normalize(1.333*d+(1.333*c1-sqrt(k))*n); float F=0.02+0.98*pow(1-sqrt(k),5.0); r.y=max(r.y,0.01); r=normalize(r); float3 e=envS(env,r,0.0); if(abs(atan2(-r.x*sin(U.fwd.w)+r.z*cos(U.fwd.w),r.x*cos(U.fwd.w)+r.z*sin(U.fwd.w)))<U.cview.x*0.5&&asin(r.y)<U.cview.z){ float4 cc=cloudAt(U,ca,cb,r); e=skyRad(sv,U,r)*cc.a+cc.rgb; }
            float ang=dot(r,L); float dsk=exp(-(1-ang)*2600)*42+exp(-(1-ang)*140)*1.1; surf=(e+El*dsk)*(1-F)*1.777*0.75+deep*F; } else surf=deep*1.25;
        float fo=0; for(int c=0;c<3;c++) fo+=mom.sample(sRepeat,q/U.L[c],c,level(1)).w; fo=saturate(fo); if(fo>0.02){ float t=foamT.sample(sRepeat,q/6.0,level(lod)).r; float f=smoothstep(1-fo,1-fo+0.3,t); surf=mix(surf,(El*0.6+Ea)/PI*0.5*float3(0.8,0.95,1.0),f*0.8); }
    }
    float Tm=min(T,70.0); float3 trn=exp(-K*T); float3 sc=0; const int NS=14; float j=ign(i.pos.xy+float(U.tick.y%8)*5.588); float dtm=Tm/NS;
    for(int s=0;s<NS;s++){ float t=(s+j)*dtm; float3 p=o+d*t; float dep=max(0.05,U.sea.x-p.y); float2 q=p.xz-lw.xz/min(lw.y,-0.2)*-dep*-1.0; float f=focusAt(sl,U,q*0.42,min(dep,6.0)); f=mix(1.0,pow(f,1.7),exp(-dep*0.05));
        float3 Ld=El*Fin*exp(-K*dep/max(-lw.y,0.3)); sc+=exp(-K*t)*(Ld*f*phase*1.35+Ea*exp(-K*dep*1.2)/(4*PI))*bb*3.4*dtm; }
    float3 col=surf*trn+sc;
    // drifting motes
    for(int k=0;k<3;k++){ float z=1.2+k*1.9; float2 pp=(i.uv-0.5)*float2(U.res.x/U.res.y,1)*z*7+float2(U.cam.w*0.05,U.cam.w*(0.02+0.012*k))+k*7.3; int2 ce=int2(floor(pp)); float3 h=hash33(int3(ce,k)); float r=length(fract(pp)-0.2-0.6*h.xy); col+=(El*0.05+Ea*0.012)*exp(-K*(z*2+depth))*smoothstep(0.045*h.z,0.0,r)*step(0.72,h.z); }
    return float4(col,1);
}

// ───────── Orbit: the same weather, from 400 km up ─────────
inline float planetCloud(texture3d<float> n,float3 p,constant FrameU& U,float lod){
    float t=U.sky3x.w; float3 q=p;
    for(int k=0;k<3;k++){ float3 h=hash33(int3(k+int(U.sky3y.w)*5,3,7))*2-1; float3 c=normalize(U.grid2.xyz+h*0.23*(k+0.6)); float dd=length(p-c); float R=0.055+0.06*hash21(int2(k,9)); float a=exp(-dd/R)*2.3*(h.y>0?1.0:-1.0)*mix(0.6,1.1,U.cloud.x); float cs,sn=sincos(a,cs); float3 v=q-c; q=c+v*cs+cross(c,v)*sn+c*dot(c,v)*(1-cs); }
    float3 w=float3(n.sample(sRepeat,q*3.1+0.13,level(lod)).x,n.sample(sRepeat,q*3.1+0.57,level(lod)).x,n.sample(sRepeat,q*3.1+0.83,level(lod)).x)-0.5;
    float3 a=q+w*0.075+t; float big=n.sample(sRepeat,a*2.3,level(lod)).x*0.6+n.sample(sRepeat,a*5.9,level(lod)).x*0.4;
    float m=n.sample(sRepeat,a*17,level(lod)).x*0.5+n.sample(sRepeat,a*41,level(lod)).x*0.3+n.sample(sRepeat,(a+w*0.02)*113,level(lod)).y*0.2;
    float cv=mix(0.36,0.62,U.cloud.x); return smoothstep(1-cv,1-cv+0.30,big*0.62+m*0.38+0.06)*(0.45+0.75*m);
}
fragment float4 planetFS(FV i [[stage_in]], constant FrameU& U [[buffer(0)]], texture2d<float> tr [[texture(0)]], texture2d<float> ms [[texture(1)]], texture3d<float> nz [[texture(2)]]){
    float3 d=rayDir(U,i.uv); float alt=U.grid2.w; float3 up=U.grid2.xyz,o=up*(Rg+alt); float3 L=U.sun.xyz; float r=Rg+alt,mu=dot(up,d);
    float dg=r*r*(mu*mu-1)+Rg*Rg; float tg=(dg>0&&mu<0)?-r*mu-sqrt(dg):-1; float da=r*r*(mu*mu-1)+Rt*Rt; if(da<=0){ float3 s=starField(U,d)*1.0*saturate(1-U.sun.w*0+0.0+1.0); return float4(s*2.0+(dot(d,L)>0.99998?float3(400):float3(0)),1); }
    float ta=max(0.0,-r*mu-sqrt(da)),tb=tg>0?tg:-r*mu+sqrt(da); float3 col=0; float px=U.right.w*2/U.res.x;
    if(tg>0){ float3 p=o+d*tg,n=normalize(p); float nl=dot(n,L); float lod=clamp(log2(tg*px/Rg/max(-dot(n,d),0.08)*128*41)*1.0-1.0,0.0,5.0);
        float3 E=sunT(tr,Rg+0.01,nl); float day=max(nl,0.0); float3 amb=multiS(ms,Rg+0.5,nl)*2.6;
        float3 H=normalize(L-d); float ch=dot(n,H); float s2=0.010+0.0022*U.wind.z; float gx=exp(-(1/(ch*ch)-1)/s2)/(PI*s2*ch*ch*ch*ch); float F=0.02+0.98*pow(1-saturate(dot(H,-d)),5.0); float patchy=0.65+0.7*nz.sample(sRepeat,n*60,level(lod)).x;
        float3 sea=float3(0.0035,0.0125,0.034)*(E*day+amb*PI)/PI*3.0+E*F*gx*patchy/(4*max(-dot(n,d),0.12))*step(0.0,nl); float fr=0.02+0.98*pow(1-saturate(-dot(n,d)),5.0); sea+=amb*fr*0.5;
        float c=planetCloud(nz,n,U,lod); float cs=planetCloud(nz,normalize(n+L*0.0016/max(nl,0.12)),U,lod+1); float sh=planetCloud(nz,normalize(n+L*0.0035/max(nl,0.15)),U,lod+1);
        sea*=1-0.62*sh; float3 Ec=sunT(tr,Rg+6.0,nl); float lit=saturate(1.12-1.0*cs)*0.75+0.35*saturate(c-cs+0.3); float3 cl=(Ec*saturate(nl*1.1+0.02)*lit*1.05+amb*PI*0.55)*0.82/PI; col=mix(sea,cl,saturate(c*1.25));
        // storms flicker on the night side
        float3 fc=floor(n*90); float fh=hash33(int3(fc)).x; float fl=step(0.985,fh)*step(0.80,fract(U.cam.w*0.23+fh*77))*step(0.5,fract(U.cam.w*6.1+fh*13)); col+=fl*c*float3(0.6,0.7,1.0)*0.012*smoothstep(0.03,-0.08,nl)*sq(smoothstep(0.48,0.0,length(fract(n*90)-0.5)));
        col+=(0.12+c)*float3(0.55,0.68,1)*(2.2e-4+U.moon.w*0.11); }
    else col+=starField(U,d)*2.0+(dot(d,L)>0.999989?float3(300):float3(0));
    float3 thr=1,S=0; const int NS=22; float c=dot(d,L); float pr=phR(c),pm=phM(c,0.8); float len=tb-ta;
    for(int k=0;k<NS;k++){ float a=float(k)/NS,b=float(k+1)/NS; if(tg>0){a=1-(1-a)*(1-a);b=1-(1-b)*(1-b);} float t0=ta+len*a,t1=ta+len*b,t=0.5*(t0+t1),dt=t1-t0; float3 p=o+d*t; float rr=length(p); float muS=dot(p/rr,L); Med m=medium(rr-Rg,1.0); float3 at=exp(-m.ext*dt);
        S+=thr*(sunT(tr,rr,muS)*(m.sr*pr+m.sm*pm)+multiS(ms,rr,muS)*(m.sr+m.sm))*(1-at)/max(m.ext,1e-8); float gl=exp(-sq((rr-Rg-94)/4)); S+=thr*gl*float3(0.12,0.40,0.16)*4.0e-7*dt; thr*=at; }
    return float4(col*thr+S*U.sun.w,1);
}


// Foam lace tile, baked once: R = connected bubble lace ranked 0..1, G = fine bubbles, B = clump variation, A = height
inline float2 vor2(float2 p,int per,uint seed){ int2 c=int2(floor(p)); float2 f=fract(p); float a=9,b=9;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){ int2 o=int2(x,y); int2 q=((c+o)%per+per)%per; float2 h=hash33(int3(q,int(seed))).xy; float d=length(float2(o)+h-f); if(d<a){b=a;a=d;} else if(d<b) b=d; } return float2(a,b); }
inline float pn2(float2 p,int per,int seed){ return perlin3(float3(p,0.5),per,seed); }
kernel void bakeFoam(texture2d<float,access::write> o [[texture(0)]], uint2 id [[thread_position_in_grid]]){
    float2 p=(float2(id)+0.5)/float(o.get_width());
    float2 w=float2(pn2(p*6,6,1)+0.5*pn2(p*14,14,3),pn2(p*6,6,2)+0.5*pn2(p*14,14,4))*0.055; float2 q=p+w;
    float big=saturate(0.5+0.95*(pn2(p*5,5,7)+0.55*pn2(p*11,11,8)+0.3*pn2(p*23,23,9)));
    // Sea foam gathers along the lines where the water converges: the zero contours of a strongly folded field. Ranked 0..1, a high threshold
    // leaves a few curling ribbons, a low one leaves sheets with holes torn in them, and both come from the same pattern.
    float2 w2=float2(pn2(p*4,4,21)+0.6*pn2(p*9,9,23)+0.35*pn2(p*19,19,25),pn2(p*4,4,22)+0.6*pn2(p*9,9,24)+0.35*pn2(p*19,19,26))*0.115; float2 g=p+w2;
    float n1=pn2(g*6,6,31)+0.25*pn2(g*15,15,33),n2=pn2(g*14,14,32)+0.25*pn2(g*33,33,34),n3=pn2((p+w2*0.6)*38,38,35);
    float r1=1-tanh(abs(n1)*4.6),r2=1-tanh(abs(n2)*4.6),r3=1-tanh(abs(n3)*4.2);
    float2 v3=vor2(q*47,47,13),v4=vor2((p+w*0.3)*110,110,14); float cell=1-smoothstep(0.0,0.42,v3.y-v3.x);
    float lace=saturate((max(r1*0.95,r2*0.72)*0.70+r3*0.17+cell*0.13)*1.12+(big-0.5)*0.22);
    float bub=1-smoothstep(0.15,0.75,v4.x);
    o.write(float4(saturate(lace),bub,big,saturate(lace*0.7+bub*0.3)),id);
}

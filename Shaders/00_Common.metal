#include <metal_stdlib>
using namespace metal;

constant float PI = 3.14159265358979;
constant float G  = 9.80665;

// Mirrors struct FrameU in Renderer.swift. Everything is 16-byte aligned on purpose.
struct FrameU {
    float4x4 viewProj;
    float4 cam;        // xyz position, w = wrapped seconds
    float4 right;      // w = tan(half fov x)
    float4 up;         // w = tan(half fov y)
    float4 fwd;        // w = world heading (radians)
    float4 sun;        // direction, w = irradiance
    float4 moon;       // direction, w = irradiance
    float4 moonB;      // rgb tint, w = illuminated fraction
    float4 wind;       // xz unit direction, z = speed m/s, w = gustiness
    float4 sea;        // tide, Hs, choppiness, residual slope variance
    float4 L;          // cascade sizes
    float4 foamThr;    // jacobian threshold per cascade
    float4 absorb;     // water absorption per metre, w = turbidity
    float4 scatter;    // water backscatter per metre, w = sss strength
    float4 cloud;      // coverage, density, base km, top km
    float4 cloud2;     // cirrus, wind offset x km, z km, rain
    float4 air;        // haze, fog density, exposure bias, lightning
    float4 bolt;       // lightning azimuth, distance km, seed, bolt visibility
    float4 grid;       // mode, rmin, rmax, half angle
    float4 grid2;      // cols, rows, centre x, centre z
    float4 swe;        // x0, z0, dx, enabled
    float4 swe2;       // nx, nz, relax x, amplitude
    float4 res;        // render w,h, output w,h
    float4 cview;      // cloud view: az span, el min, el max, crossfade
    float4 ctime;      // seconds since cloud set A captured, B captured, cloud wind speed km/s, night
    float4 look;       // vignette, grain, saturation, contrast
    float4 sand;       // rgb, w = view kind
    float4 sky3x;      // rows: world -> equatorial
    float4 sky3y;
    float4 sky3z;
    float4 vp;         // active fraction of the render target (x,y), pixel angle, unused
    float4 mssv;       // slope variance per cascade, for distances where a cascade is sub-pixel
    float4 drift;      // distance the wind has carried the gusts (m), unused
    uint4  tick;       // time ticks, frame, stars, flags
};

struct Part {          // one wave system
    float4 a;          // peak omega, gamma, energy scale, spread s
    float4 b;          // dir x, dir z, hf cutoff (multiple of peak), kind (0 wind, 1 swell)
};
struct SpecU {
    Part   p[5];
    float4 L;
    float4 kmin;
    float4 kmax;
    float4 misc;       // day blend cos, sin, coastal, depth
    uint4  seed;       // seed today, seed tomorrow
};

constexpr sampler sLinear(filter::linear, mip_filter::linear, address::clamp_to_edge);
constexpr sampler sRepeat(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler sAniso(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
constexpr sampler sDome(filter::linear, mip_filter::linear, s_address::repeat, t_address::clamp_to_edge);

inline float sat(float x){ return saturate(x); }
inline float sq(float x){ return x*x; }
inline float remap(float v,float a,float b,float c,float d){ return c+(v-a)/(b-a)*(d-c); }
inline float remap01(float v,float a,float b){ return saturate((v-a)/(b-a)); }
inline float lum(float3 c){ return dot(c,float3(0.2126,0.7152,0.0722)); }

inline uint pcg(uint v){ uint s=v*747796405u+2891336453u; uint w=((s>>((s>>28u)+4u))^s)*277803737u; return (w>>22u)^w; }
inline uint3 pcg3(uint3 v){ v=v*1664525u+1013904223u; v.x+=v.y*v.z; v.y+=v.z*v.x; v.z+=v.x*v.y; v^=v>>16u; v.x+=v.y*v.z; v.y+=v.z*v.x; v.z+=v.x*v.y; return v; }
inline float3 hash33(int3 p){ return float3(pcg3(uint3(p+int3(32768))))*(1.0/4294967295.0); }
inline float  hash21(int2 p){ return float(pcg(uint(p.x)+pcg(uint(p.y))))*(1.0/4294967295.0); }
inline float2 hash22(int2 p){ return hash33(int3(p,17)).xy; }

inline float vnoise(float2 p){
    int2 i=int2(floor(p)); float2 f=fract(p); f=f*f*f*(f*(f*6-15)+10);
    return mix(mix(hash21(i),hash21(i+int2(1,0)),f.x),mix(hash21(i+int2(0,1)),hash21(i+int2(1,1)),f.x),f.y);
}
inline float fbm2(float2 p,int o){ float a=0.5,s=0,n=0; for(int i=0;i<o;i++){ s+=a*vnoise(p); n+=a; p=float2(0.8*p.x-0.6*p.y,0.6*p.x+0.8*p.y)*2.03+13.7; a*=0.5;} return s/n; }

// interleaved gradient noise: cheap, well distributed, no texture
inline float ign(float2 p){ return fract(52.9829189*fract(dot(p,float2(0.06711056,0.00583715)))); }

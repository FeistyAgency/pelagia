"""Fit tidal harmonics + monthly climatology for each spot from Open-Meteo (public coordinates only). Writes Resources/spots.json"""
import json,sys,time,urllib.request,urllib.parse,datetime as dt
import numpy as np
SPOTS=[("Uluwatu","Bali",-8.815,115.075,262,"reef"),("Bondi","Sydney",-33.893,151.290,125,"gold"),("Pipeline","Oahu",21.670,-158.065,322,"coral"),("Nazaré","Portugal",39.605,-9.090,285,"gold"),
("Teahupo'o","Tahiti",-17.870,-149.270,215,"dark"),("Jeffreys Bay","South Africa",-34.055,24.945,125,"gold"),("Mavericks","California",37.492,-122.515,265,"grey"),("Hossegor","France",43.665,-1.460,278,"gold"),
("Tofino","British Columbia",49.090,-125.920,230,"grey"),("Unstad","Lofoten",68.275,13.540,315,"grey"),("Raglan","New Zealand",-37.815,174.790,262,"dark"),("Chiba","Japan",35.360,140.420,95,"dark"),
("Cloudbreak","Fiji",-17.890,177.180,215,"coral"),("Skeleton Bay","Namibia",-22.910,14.380,285,"gold"),("Montauk","New York",41.020,-71.860,150,"gold"),("Thurso","Scotland",58.620,-3.520,340,"grey"),("Margaret River","Western Australia",-33.970,114.960,262,"coral")]
def get(base,**q):
    u=base+"?"+urllib.parse.urlencode(q)
    for k in range(4):
        try: return json.load(urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"tide-calibration"}),timeout=60))
        except Exception as e: err=e; time.sleep(3+5*k)
    raise err
d0=dt.datetime(2000,1,1,12,tzinfo=dt.timezone.utc)
def args(t):  # t: hours since J2000 noon UTC -> V in radians
    D=t/24; T=15*(t+12)
    s=218.3164477+13.17639648*D; h=280.46646+0.98564736*D; p=83.3532465+0.11140353*D
    V={"M2":2*T-2*s+2*h,"S2":2*T,"N2":2*T-3*s+2*h+p,"K2":2*T+2*h,"K1":T+h-90,"O1":T-2*s+h+90,"P1":T-h+90,"Q1":T-3*s+h+p+90,"M4":4*T-4*s+4*h,"MF":2*s}
    return {k:np.radians(np.mod(v,360)) for k,v in V.items()}
out=[]
for name,reg,lat,lon,face,sand in SPOTS:
    m=get("https://marine-api.open-meteo.com/v1/marine",latitude=lat,longitude=lon,hourly="sea_level_height_msl,wave_height,swell_wave_height,swell_wave_period,swell_wave_direction,wind_wave_height,sea_surface_temperature",start_date="2025-12-20",end_date="2026-12-20")["hourly"]
    w=get("https://archive-api.open-meteo.com/v1/archive",latitude=lat,longitude=lon,hourly="wind_speed_10m,wind_direction_10m,cloud_cover,precipitation,pressure_msl,temperature_2m",wind_speed_unit="ms",start_date="2025-12-15",end_date="2026-12-15")["hourly"]
    f=lambda a:np.array([np.nan if v is None else v for v in a],float)
    tt=np.array([(dt.datetime.fromisoformat(x).replace(tzinfo=dt.timezone.utc)-d0).total_seconds()/3600 for x in m["time"]]); z=f(m["sea_level_height_msl"]); ok=~np.isnan(z)
    rec=dict(name=name,region=reg,lat=lat,lon=lon,facing=face,sand=sand)
    if ok.sum()>2000:
        V=args(tt[ok]); ks=list(V); A=np.column_stack([np.ones(ok.sum())]+[g(V[k]) for k in ks for g in (np.cos,np.sin)]); c,*_=np.linalg.lstsq(A,z[ok],rcond=None); r=z[ok]-A@c
        rec["tide"]={k:[round(float(c[1+2*i]),4),round(float(c[2+2*i]),4)] for i,k in enumerate(ks)}; rec["rms"]=round(float(r.std()),3); rec["n"]=int(ok.sum())
    mon=np.array([int(x[5:7]) for x in m["time"]]); mw=np.array([int(x[5:7]) for x in w["time"]]); rows=[]
    Hs,Sh,Sp,Sd,Wh,ST=[f(m[k]) for k in ("wave_height","swell_wave_height","swell_wave_period","swell_wave_direction","wind_wave_height","sea_surface_temperature")]
    ws,wd,cc,pr,mp,ta=[f(w[k]) for k in ("wind_speed_10m","wind_direction_10m","cloud_cover","precipitation","pressure_msl","temperature_2m")]
    def cdir(d,wt): 
        g=~(np.isnan(d)|np.isnan(wt)); a=np.radians(d[g]); x=(wt[g]*np.cos(a)).sum(); y=(wt[g]*np.sin(a)).sum(); return float(np.degrees(np.arctan2(y,x))%360), float(np.hypot(x,y)/max(wt[g].sum(),1e-6))
    q=lambda v,p:round(float(np.nanpercentile(v,p)),2)
    for k in range(1,13):
        a=mon==k;b=mw==k; sd,_=cdir(Sd[a],Sh[a]); dd,co=cdir(wd[b],ws[b])
        rows.append(dict(hs=[q(Hs[a],10),q(Hs[a],50),q(Hs[a],95)],tp=[q(Sp[a],20),q(Sp[a],50),q(Sp[a],90)],sdir=round(sd),wind=[q(ws[b],10),q(ws[b],50),q(ws[b],95)],wdir=round(dd),wcon=round(co,2),cloud=[q(cc[b],20),q(cc[b],50),q(cc[b],80)],rain=round(float(np.nanmean(pr[b]>0.2)),3),p=[q(mp[b],5),q(mp[b],50),q(mp[b],95)],air=[q(ta[b],10),q(ta[b],90)],sst=round(float(np.nanmean(ST[a])),1)))
    rec["months"]=rows; out.append(rec); print(name,rec.get("rms"),rec.get("n"),{k:round(float(np.hypot(*v)),3) for k,v in rec.get("tide",{}).items()},rows[11]["hs"],rows[11]["wind"],rows[11]["cloud"],flush=True); time.sleep(0.6)
json.dump(out,open(sys.argv[1],"w"),ensure_ascii=False,separators=(",",":"))

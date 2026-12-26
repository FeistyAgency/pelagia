import Foundation

/// Optional: follow the real forecast for the chosen break (Open-Meteo, no key). Off unless switched on.
/// Only the famous break's public coordinates are sent, never this Mac's location.
final class LiveFeed {
    private struct M: Decodable { struct H: Decodable { let time:[Double]; let wind_wave_height,wind_wave_period,swell_wave_height,swell_wave_period,swell_wave_direction,secondary_swell_wave_height,secondary_swell_wave_period,secondary_swell_wave_direction,sea_surface_temperature:[Double?] }; let hourly: H }
    private struct W: Decodable { struct H: Decodable { let time:[Double]; let wind_speed_10m,wind_direction_10m,cloud_cover_low,cloud_cover_mid,cloud_cover_high,precipitation,pressure_msl,temperature_2m,visibility,weather_code:[Double?] }; let hourly: H }
    private var m: M?,w: W?,name="",at=0.0,busy=false
    func fetch(_ s: Spot,done: @escaping ()->Void) {
        let now=Date().timeIntervalSince1970; if busy||(name==s.name&&now-at<3*3600) {return}; busy=true; let q="latitude=\(s.lat)&longitude=\(s.lon)&timeformat=unixtime&forecast_days=3&past_days=1&hourly="
        let a=URL(string:"https://marine-api.open-meteo.com/v1/marine?"+q+"wind_wave_height,wind_wave_period,swell_wave_height,swell_wave_period,swell_wave_direction,secondary_swell_wave_height,secondary_swell_wave_period,secondary_swell_wave_direction,sea_surface_temperature")!,b=URL(string:"https://api.open-meteo.com/v1/forecast?"+q+"wind_speed_10m,wind_direction_10m,cloud_cover_low,cloud_cover_mid,cloud_cover_high,precipitation,pressure_msl,temperature_2m,visibility,weather_code&wind_speed_unit=ms")!
        Task { do { let c=URLSession(configuration:.ephemeral); let (x,_)=try await c.data(from:a); let (y,_)=try await c.data(from:b); let mm=try JSONDecoder().decode(M.self,from:x),ww=try JSONDecoder().decode(W.self,from:y); await MainActor.run { self.m=mm; self.w=ww; self.name=s.name; self.at=now; self.busy=false; done() } } catch { await MainActor.run { self.busy=false; done() } } }
    }
    func has(_ s: Spot)->Bool { name==s.name&&m != nil&&w != nil }
    private static func pick(_ v: [Double?],_ i: Int,_ f: Double,_ d: Double)->Double { let a=i<v.count ? v[i]:nil,b=i+1<v.count ? v[i+1]:nil; return mix(a ?? b ?? d,b ?? a ?? d,f) }
    func state(_ s: Spot,_ t: Double,base: SeaState)->SeaState? {
        guard has(s),let h=m?.hourly,let g=w?.hourly,let t0=h.time.first,let t1=g.time.first else {return nil}; var o=base; let x=(t-t0)/3600,i=Int(floor(x)),f=x-floor(x); guard i>=0,i<h.time.count-1 else {return nil}; let y=(t-t1)/3600,j=Int(floor(y)),e=y-floor(y); guard j>=0,j<g.time.count-1 else {return nil}; let P=Self.pick
        o.seaHs=max(0.03,P(h.wind_wave_height,i,f,0.2)); o.seaTp=max(1.3,P(h.wind_wave_period,i,f,3)); let sd=h.swell_wave_direction[i] ?? base.swells[0].dir
        o.swells[0]=Swell(hs:P(h.swell_wave_height,i,f,1),tp:max(4,P(h.swell_wave_period,i,f,10)*1.12),dir:sd,spread:50); o.swells[1]=Swell(hs:P(h.secondary_swell_wave_height,i,f,0.2),tp:max(4,P(h.secondary_swell_wave_period,i,f,9)*1.12),dir:h.secondary_swell_wave_direction[i] ?? sd,spread:34); o.swells[2].hs=0.05
        o.wind=P(g.wind_speed_10m,j,e,4); o.windDir=mixAngle(g.wind_direction_10m[j] ?? base.windDir,g.wind_direction_10m[j+1] ?? base.windDir,e); let lo=P(g.cloud_cover_low,j,e,30)/100,mi=P(g.cloud_cover_mid,j,e,20)/100,hi=P(g.cloud_cover_high,j,e,30)/100; let r=P(g.precipitation,j,e,0); o.rain=clampd(r/3.5,0,1); o.cloud=clampd(max(0.06+0.62*lo+0.28*mi,o.rain<0.05 ? 0:0.6+0.35*o.rain),0,0.98); o.cirrus=clampd(0.1+0.75*hi,0,1); let code=g.weather_code[j] ?? 0; o.lightning=code>=95 ? 0.8:0; let vis=P(g.visibility,j,e,20000); o.fog=clampd((6000-vis)/6000,0,0.85); o.haze=clampd(0.6+9000/max(vis,3000),0.5,3); o.top=2.1+1.2*o.cloud+3*o.rain; o.base=1.15-0.4*o.rain; o.density=mix(24,46,o.rain); o.pressure=P(g.pressure_msl,j,e,1013); o.air=P(g.temperature_2m,j,e,20); o.sst=P(h.sea_surface_temperature,i,f,base.sst); return o
    }
}

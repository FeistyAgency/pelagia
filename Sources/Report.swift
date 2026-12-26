import Foundation

/// Turns the sea into words and numbers a surfer would recognise.
struct Report {
    let place: String,region: String,hs: Double,tp: Double,dir: Double,wind: Double,windDir: Double,shore: String,tide: Double,rising: Bool,turnAt: Double,turnHigh: Bool,pressure: Double,trend: Double,air: Double,sst: Double,rain: Double,cloud: Double
    let curve: [Double],now: Double,rise: Double?,set: Double?,moon: Double,waxing: Bool,tz: TimeZone,phrase: String,rating: String,t: Double
    static let points=["N","NNE","NE","ENE","E","ESE","SE","SSE","S","SSW","SW","WSW","W","WNW","NW","NNW"]
    static func compass(_ d: Double)->String { points[Int((Astro.rev(d)+11.25)/22.5)%16] }
    static func zone(_ s: Spot)->TimeZone { TimeZone(secondsFromGMT:Int((s.lon/15).rounded())*3600)! }
    init(_ w: World.Snapshot,t: Double) {
        let s=w.state,sp=w.spot; self.t=t; place=sp.name; region=sp.region; hs=s.hs; let dom=s.swells.max{$0.hs*$0.hs*$0.tp<$1.hs*$1.hs*$1.tp}!; let seaRules=s.seaHs>dom.hs*1.1; tp=seaRules ? s.seaTp:dom.tp; dir=seaRules ? s.windDir:dom.dir; wind=s.wind; windDir=s.windDir
        let rel=cos((s.windDir-sp.facing)*Astro.rad); shore=s.wind<1.6 ? "calm":rel>0.4 ? "onshore":rel < -0.4 ? "offshore":"cross-shore"
        tide=sp.tideHeight(t); rising=sp.tideHeight(t+300)>tide; var k=t,h=tide; let up=rising; repeat { let n=sp.tideHeight(k+600); if (n>h) != up {break}; h=n; k+=600 } while k<t+15*3600; turnAt=k; turnHigh=up
        pressure=s.pressure; trend=w.living ? w.climate.at(t+3*3600).pressure-s.pressure:0; air=s.air; sst=s.sst; rain=s.rain; cloud=s.cloud
        let st=t-8*3600; curve=(0...72).map{sp.tideHeight(st+Double($0)*1200)}; now=8.0/24; let rs=Astro.riseSet(t,lat:sp.lat,lon:sp.lon); rise=rs.rise; set=rs.set; let il=Astro.illum(Astro.j2000Days(t)); moon=il.frac; waxing=il.waxing; tz=sp.name==Spot.home.name ? TimeZone.current:Self.zone(sp)
        let size=hs<0.4 ? "Flat":hs<0.9 ? "Small":hs<1.6 ? "Fun-sized":hs<2.6 ? "Solid":hs<4 ? "Heavy":hs<7 ? "Huge":"Phenomenal"
        let q=Double(shore=="offshore" ? 2:shore=="calm" ? 2:shore=="cross-shore" ? 1:0)*(s.wind<9 ? 1:0.3)+(tp>13 ? 2:tp>9.5 ? 1:0)+(hs>0.8&&hs<3.2 ? 1.5:hs>0.5&&hs<5 ? 0.7:0); rating=q>4.6 ? "EPIC":q>3.4 ? "GOOD":q>2.2 ? "FAIR":"POOR"
        let tx=tp>15 ? "long-period groundswell":tp>10.5 ? "groundswell":tp>7.5 ? "mixed swell":"wind swell"; let wx=s.rain>0.6 ? "under driving rain":s.rain>0.2 ? "with showers passing":s.fog>0.35 ? "in thick mist":s.cloud>0.7 ? "under heavy cloud":s.cloud<0.2 ? "under open sky":""
        phrase="\(size) \(tx)\(shore=="calm" ? ", not a breath of wind":", \(shore)")\(wx.isEmpty ? "":" "+wx)."
    }
    func clock(_ t: Double?)->String { guard let t else {return "–"}; let f=DateFormatter(); f.timeZone=tz; f.dateFormat="HH:mm"; return f.string(from:Date(timeIntervalSince1970:t)) }
    var facts: String { String(format:"Place: %@, %@. Waves %.1f m at %.0f s from %@ (%@). Wind %.0f knots %@, %@. Tide %.1f m and %@, %@ at %@. Pressure %.0f hPa%@. Cloud cover %.0f%%, rain %@. Water %.0f°C. Moon %.0f%% lit.",place,region,hs,tp,Self.compass(dir),rating.lowercased(),wind*1.944,Self.compass(windDir),shore,tide,rising ? "rising":"falling",turnHigh ? "high":"low",clock(turnAt),pressure,abs(trend)>1 ? (trend>0 ? ", rising":", falling"):"",cloud*100,rain>0.5 ? "heavy":rain>0.1 ? "light":"none",sst,moon*100) }
}

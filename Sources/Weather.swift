import Foundation

enum Hash {
    static func u(_ i: Int64,_ s: UInt64)->Double { var z=UInt64(bitPattern:i) &* 0x9E3779B97F4A7C15 &+ s &* 0xD1B54A32D192ED03 &+ 0x632BE59BD9B4E019; z=(z^(z>>30)) &* 0xBF58476D1CE4E5B9; z=(z^(z>>27)) &* 0x94D049BB133111EB; z^=z>>31; return Double(z>>11)/9007199254740992.0 }
    static func g(_ i: Int64,_ s: UInt64)->Double { let a=max(u(i,s),1e-12),b=u(i,s &+ 7919); return sqrt(-2*log(a))*cos(2*Double.pi*b) }
}
/// Smooth unit-variance noise in time. Deterministic, so every machine at this spot sees the same weather at the same moment.
func gnoise(_ t: Double,_ period: Double,_ seed: UInt64)->Double {
    let x=t/period,i=Int64(floor(x)),f=x-floor(x); var s=0.0,n=0.0
    for k in -1...2 { let d=f-Double(k); let w=exp(-d*d*1.6); s+=w*Hash.g(i+Int64(k),seed); n+=w*w }
    return s/sqrt(n)
}
func cdf(_ z: Double)->Double { 0.5*erfc(-z/1.41421356) }
func quant(_ p: Double,_ lo: (Double,Double),_ mid: (Double,Double),_ hi: (Double,Double))->Double {
    if p<mid.0 { return max(0,mid.1+(p-mid.0)/(mid.0-lo.0)*(mid.1-lo.1)) }; let u=(p-mid.0)/(hi.0-mid.0); return mid.1+(hi.1-mid.1)*(u<1 ? u*(0.6+0.4*u) : 1+(u-1)*1.6*(1/(hi.0-mid.0))*0.6)
}
func mix(_ a: Double,_ b: Double,_ t: Double)->Double { a+(b-a)*t }
func clampd(_ x: Double,_ a: Double,_ b: Double)->Double { min(max(x,a),b) }
func smooth(_ a: Double,_ b: Double,_ x: Double)->Double { let t=clampd((x-a)/(b-a),0,1); return t*t*(3-2*t) }
func mixAngle(_ a: Double,_ b: Double,_ t: Double)->Double { var d=(b-a).truncatingRemainder(dividingBy:360); if d>180 {d-=360}; if d < -180 {d+=360}; return Astro.rev(a+d*t) }

struct Swell { var hs=0.0,tp=10.0,dir=270.0,spread=30.0 }   // dir: compass bearing it comes FROM
struct SeaState {
    var wind=5.0,windDir=270.0,gust=0.3
    var seaHs=0.5,seaTp=4.0
    var swells=[Swell(),Swell(),Swell()]
    var pressure=1013.0,cloud=0.4,density=1.0,base=1.1,top=2.6,cirrus=0.3,rain=0.0,lightning=0.0,haze=1.0,fog=0.0,air=20.0,sst=20.0
    var hs: Double { sqrt(seaHs*seaHs+swells.reduce(0){$0+$1.hs*$1.hs}) }
    static func lerp(_ a: SeaState,_ b: SeaState,_ t: Double)->SeaState {
        if t<=0 {return a}; if t>=1 {return b}; var o=a
        for k in [\SeaState.wind,\.gust,\.seaHs,\.seaTp,\.pressure,\.cloud,\.density,\.base,\.top,\.cirrus,\.rain,\.lightning,\.haze,\.fog,\.air,\.sst] { o[keyPath:k]=mix(a[keyPath:k],b[keyPath:k],t) }
        o.windDir=mixAngle(a.windDir,b.windDir,t)
        for i in 0..<3 { o.swells[i]=Swell(hs:mix(a.swells[i].hs,b.swells[i].hs,t),tp:mix(a.swells[i].tp,b.swells[i].tp,t),dir:mixAngle(a.swells[i].dir,b.swells[i].dir,t),spread:mix(a.swells[i].spread,b.swells[i].spread,t)) }
        return o
    }
}

/// A continuous, endless weather record for one place, shaped by a year of that place's measured climate.
struct Climate {
    let spot: Spot; let seed: UInt64
    init(_ s: Spot) { spot=s; var h: UInt64=1469598103934665603; for b in s.name.utf8 { h=(h^UInt64(b)) &* 1099511628211 }; seed=h }

    func month(_ t: Double)->(Spot.Month,Spot.Month,Double) {
        let c=Calendar(identifier:.gregorian).dateComponents(in:TimeZone(secondsFromGMT:0)!,from:Date(timeIntervalSince1970:t)); let m=Double(c.month!-1)+(Double(c.day!)-15.5)/30.5; let i=Int(floor(m))
        return (spot.months[(i+12)%12],spot.months[(i+13)%12],m-floor(m))
    }
    func clim(_ t: Double,_ f: (Spot.Month)->Double)->Double { let (a,b,w)=month(t); return mix(f(a),f(b),w) }
    func climA(_ t: Double,_ f: (Spot.Month)->Double)->Double { let (a,b,w)=month(t); return mixAngle(f(a),f(b),w) }

    func storm(_ t: Double)->Double { (0.78*gnoise(t,5.6*86400,seed)+0.52*gnoise(t,2.2*86400,seed&+1)+0.34*gnoise(t,0.8*86400,seed&+2))/1.0 }
    func solarHour(_ t: Double)->Double { (t/3600+spot.lon/15).truncatingRemainder(dividingBy:24) }

    func windOnly(_ t: Double)->(speed: Double,dir: Double) {
        let z=0.72*storm(t)+0.55*gnoise(t,0.42*86400,seed&+3)+0.35*gnoise(t,2.6*3600,seed&+4)
        let p10=clim(t){$0.wind[0]},p50=clim(t){$0.wind[1]},p95=clim(t){$0.wind[2]}
        var sp=quant(cdf(z),(0.10,p10),(0.50,p50),(0.95,p95)); let con=clim(t){$0.wcon}
        var dir=climA(t){$0.wdir}+(1-con)*95*gnoise(t,2.4*86400,seed&+5)+16*gnoise(t,0.5*86400,seed&+6)
        // land breeze before dawn, sea breeze after noon; strong synoptic wind drowns both
        let h=solarHour(t); let sea: Double=smooth(10.5,14.5,h)*(1-smooth(17.5,21,h)); let land: Double=1-smooth(6.5,9.5,h)+smooth(22,24,h); let br: Double=sea*4.2-land*2.4; let w: Double=1-smooth(6,13,sp)
        let on=spot.facing*Astro.rad,d=dir*Astro.rad; let x=sp*cos(d)+br*w*cos(on),y=sp*sin(d)+br*w*sin(on)
        sp=max(0.4,hypot(x,y)); dir=Astro.rev(atan2(y,x)/Astro.rad); return (sp,dir)
    }
    func at(_ t: Double)->SeaState {
        var s=SeaState(); let z=storm(t),(sp,dir)=windOnly(t); s.wind=sp; s.windDir=dir; s.gust=clampd(0.25+0.12*z+0.12*gnoise(t,3*3600,seed&+8),0.1,0.7)
        // wind sea remembers the last 15 hours of wind
        var e=0.0,n=0.0; for k in 0..<8 { let q=windOnly(t-Double(k)*2*3600); let off=cos((q.dir-spot.facing)*Astro.rad); let fetch=mix(0.16,1.0,smooth(-0.35,0.45,off)); let w=exp(-Double(k)*0.34); e+=w*pow(q.speed*fetch,2); n+=w }
        let u2=e/n; s.seaHs=clampd(0.0190*u2,0.03,13); s.seaTp=clampd(3.95*sqrt(s.seaHs),1.3,17)
        // groundswell trains from storms over the horizon. Period leads height: forerunners arrive first.
        let h10=clim(t){$0.hs[0]},h50=clim(t){$0.hs[1]},h95=clim(t){$0.hs[2]},t20=clim(t){$0.tp[0]},t50=clim(t){$0.tp[1]},t90=clim(t){$0.tp[2]},sd=climA(t){$0.sdir}
        let g=0.85*gnoise(t,4.3*86400,seed&+11)+0.5*gnoise(t,1.7*86400,seed&+12),lead=0.85*gnoise(t+0.8*86400,4.3*86400,seed&+11)+0.5*gnoise(t+0.4*86400,1.7*86400,seed&+12)
        let H=quant(cdf(g),(0.10,h10),(0.50,h50),(0.95,h95))
        s.swells[0]=Swell(hs:H*0.92,tp:clampd(quant(cdf(0.75*lead+0.5*gnoise(t,2.2*86400,seed&+13)),(0.20,t20),(0.50,t50+0.8),(0.90,t90+2.4)),6,22),dir:sd+13*gnoise(t,3.1*86400,seed&+14),spread:55+14*gnoise(t,5*86400,seed&+15))
        s.swells[1]=Swell(hs:h50*0.42*exp(0.45*gnoise(t,2.9*86400,seed&+16)),tp:clampd(t50*0.80+1.6*gnoise(t,2.4*86400,seed&+17),5.5,16),dir:sd+34*gnoise(t,3.7*86400,seed&+18),spread:26)
        s.swells[2]=Swell(hs:h50*0.20*exp(0.55*gnoise(t,3.3*86400,seed&+19)),tp:clampd(t90+2.5+2.0*gnoise(t,3*86400,seed&+20),12,22),dir:sd+22*gnoise(t,4.4*86400,seed&+21),spread:80)
        for i in 0..<3 { let d=mixAngle(spot.facing,s.swells[i].dir,1)-spot.facing; let r=(d+540).truncatingRemainder(dividingBy:360)-180; s.swells[i].dir=Astro.rev(spot.facing+clampd(r,-62,62)) }  // only what the coast can see
        let c20=clim(t){$0.cloud[0]},c50=clim(t){$0.cloud[1]},c80=clim(t){$0.cloud[2]}
        let cz=0.62*z+0.5*gnoise(t,0.38*86400,seed&+22)+0.42*gnoise(t,2.3*3600,seed&+23); let cc=clampd(quant(cdf(cz),(0.20,c20),(0.50,c50),(0.80,c80))/100,0.02,1)
        s.cloud=0.10+0.66*pow(cc,2.0)*mix(0.45,1.0,cdf(cz)); let pr=clim(t){$0.rain},wet=cdf(0.7*z+0.72*gnoise(t,1.5*3600,seed&+24))
        s.rain=smooth(1-pr*1.1,1-pr*0.25,wet)*smooth(0.35,0.7,s.cloud); s.cloud=max(s.cloud,s.rain<0.05 ? 0:0.62+0.32*s.rain)
        let conv=smooth(12,17,solarHour(t))*(abs(spot.lat)<32 ? 1:0.4); s.lightning=s.rain*smooth(0.35,0.95,s.rain+0.35*conv)*(abs(spot.lat)<40 ? 1:0.35)
        s.top=2.0+1.1*s.cloud+3.2*s.rain+0.8*conv*gnoise(t,5*3600,seed&+25).magnitude; s.base=clampd(1.15-0.45*s.rain+0.15*gnoise(t,86400,seed&+26),0.5,1.6); s.density=mix(24,48,s.rain); s.cirrus=clampd(0.42+0.34*gnoise(t,1.3*86400,seed&+27),0,1)
        s.pressure=quant(1-cdf(z*0.95),(0.05,clim(t){$0.p[0]}),(0.50,clim(t){$0.p[1]}),(0.95,clim(t){$0.p[2]}))+1.1*cos((solarHour(t)-10)/12*2*Double.pi)
        s.haze=clampd(0.9+0.5*gnoise(t,2*86400,seed&+28)+0.6*s.rain+0.045*max(0,sp-9),0.35,3.2)
        let calm=1-smooth(1.5,4.5,sp); s.fog=calm*smooth(1.0,1.8,gnoise(t,1.6*86400,seed&+29)+0.3)*(1-smooth(8,10.5,solarHour(t)))*0.45+s.rain*0.07
        s.air=mix(clim(t){$0.air[0]},clim(t){$0.air[1]},0.5+0.45*cos((solarHour(t)-14.2)/12*Double.pi)); s.sst=clim(t){$0.sst}; return s
    }
}

enum Mood: String,CaseIterable {
    case live="Living Weather",glass="Dead Calm",dawn="Glassy Dawn Patrol",ground="Long-Period Groundswell",trade="Trade Winds",squall="Squall Line",storm="Atlantic Storm",hurricane="Hurricane",mist="Sea Mist",clearing="After the Storm",overcast="Soft Overcast"
    func state(_ b: SeaState,facing f: Double)->SeaState {
        var s=b; func sw(_ i: Int,_ h: Double,_ t: Double,_ d: Double,_ sp: Double) { s.swells[i]=Swell(hs:h,tp:t,dir:Astro.rev(f+d),spread:sp) }
        func wind(_ u: Double,_ d: Double,_ k: Double=1) { s.wind=u; s.windDir=Astro.rev(f+d); s.seaHs=0.019*u*u*k; s.seaTp=max(1.3,3.95*sqrt(s.seaHs)) }
        func sky(_ c: Double,_ base: Double,_ top: Double,_ den: Double,_ ci: Double,_ hz: Double,_ rain: Double=0,_ li: Double=0,_ fog: Double=0) { s.cloud=c;s.base=base;s.top=top;s.density=den;s.cirrus=ci;s.haze=hz;s.rain=rain;s.lightning=li;s.fog=fog }
        switch self {
        case .live: break
        case .glass: wind(0.8,170,0.4); sw(0,0.35,11,8,60); sw(1,0.12,8,-30,30); sw(2,0.10,16,14,80); sky(0.22,1.3,2.2,22,0.75,0.8); s.pressure=1024
        case .dawn: wind(2.2,178,0.25); sw(0,1.5,14,6,70); sw(1,0.35,9,-24,35); sw(2,0.3,18,16,90); sky(0.30,1.4,2.4,24,0.7,0.9); s.pressure=1020
        case .ground: wind(3.5,165,0.25); sw(0,2.9,17.5,5,90); sw(1,0.5,11,-20,40); sw(2,0.6,21,10,95); sky(0.26,1.4,2.6,24,0.6,1.0); s.pressure=1018
        case .trade: wind(9.5,28); sw(0,1.7,11,-12,40); sw(1,0.7,8,25,26); sw(2,0.2,15,0,80); sky(0.42,0.75,2.3,30,0.15,0.9); s.pressure=1016
        case .squall: wind(14,-20,0.8); sw(0,2.0,11,10,36); sw(1,0.8,8,-30,24); sw(2,0.3,15,0,60); sky(0.78,0.65,6.2,44,0.4,1.7,0.55,0.75,0.05); s.pressure=1002
        case .storm: wind(21,12,0.85); sw(0,4.6,14.5,4,30); sw(1,1.6,10,-34,20); sw(2,0.6,18,12,60); sky(0.90,0.60,4.6,44,0.5,2.0,0.42,0.30,0.06); s.pressure=978
        case .hurricane: wind(34,16,0.62); sw(0,7.6,16,2,24); sw(1,2.6,11,-40,16); sw(2,1.0,20,12,50); sky(0.98,0.45,6.5,52,0.6,3.0,0.9,0.8,0.14); s.pressure=948
        case .mist: wind(1.4,20,0.5); sw(0,0.6,12,6,60); sw(1,0.15,8,-20,30); sw(2,0.1,16,0,80); sky(0.35,0.9,1.6,20,0.6,2.6,0,0,0.75); s.pressure=1021
        case .clearing: wind(7.5,150,0.5); sw(0,3.4,15.5,3,60); sw(1,1.1,10,-22,26); sw(2,0.5,19,10,80); sky(0.52,1.0,4.4,38,0.75,0.55); s.pressure=1009
        case .overcast: wind(3.2,40,0.6); sw(0,1.55,10.5,-6,40); sw(1,0.6,7.5,18,26); sw(2,0.25,14,4,80); sky(1.0,1.2,2.6,34,0.9,2.8,0,0,0.20); s.pressure=1012
        }; return s
    }
    var icon: String { switch self { case .live:"globe.asia.australia";case .glass:"water.waves.slash";case .dawn:"sunrise";case .ground:"water.waves";case .trade:"wind";case .squall:"cloud.bolt.rain";case .storm:"cloud.heavyrain";case .hurricane:"hurricane";case .mist:"cloud.fog";case .clearing:"cloud.sun";case .overcast:"cloud" } }
}

enum ViewKind: Int { case open=0,coast=1,aerial=2,water=3,under=4,orbit=6 }
struct Vantage {
    enum Look { case offshore(Double),sun(Double),into(Double) }
    var id: String,name: String,blurb: String,icon: String,kind: ViewKind,height: Double,x: Double=0,pitch: Double,fov: Double,look: Look,rmin: Double=2,ev: Double=1
    static let all=[
        Vantage(id:"beach",name:"The Beach",blurb:"Standing at the water’s edge",icon:"figure.wave",kind:.coast,height:1.75,x:0,pitch:-5.0,fov:42,look:.offshore(-9),rmin:0.6,ev:0.74),
        Vantage(id:"cliff",name:"The Cliff",blurb:"High on the headland, sets marching in",icon:"mountain.2",kind:.coast,height:46,x:-52,pitch:-10.5,fov:58,look:.offshore(24),rmin:14,ev:0.8),
        Vantage(id:"shore",name:"The Shore",blurb:"Bare feet, wet sand, incoming tide",icon:"beach.umbrella",kind:.coast,height:2.5,x:-15,pitch:-4.6,fov:50,look:.offshore(-26),rmin:0.9,ev:0.66),
        Vantage(id:"drone",name:"Drone",blurb:"Straight down over the break",icon:"camera.metering.center.weighted",kind:.aerial,height:120,x:34,pitch:-90,fov:60,look:.offshore(90),ev:0.72),
        Vantage(id:"open",name:"Open Water",blurb:"A thousand miles from anywhere",icon:"water.waves",kind:.open,height:7.5,pitch:-3.2,fov:56,look:.into(18),rmin:2.2),
        Vantage(id:"road",name:"Golden Road",blurb:"Long lens, always facing the sun or moon",icon:"sun.horizon",kind:.open,height:16,pitch:-0.6,fov:24,look:.sun(3.5),rmin:14),
        Vantage(id:"bridge",name:"The Bridge",blurb:"Twelve metres up, bow into the weather",icon:"ferry",kind:.open,height:9,pitch:-3.0,fov:50,look:.into(-10),rmin:5),
        Vantage(id:"line",name:"Waterline",blurb:"Treading water, eye level with the swell",icon:"figure.open.water.swim",kind:.water,height:0.62,pitch:1.2,fov:62,look:.into(30),rmin:0.35),
        Vantage(id:"below",name:"Beneath",blurb:"Eight metres down, looking up at the light",icon:"fish",kind:.under,height:-8,pitch:43,fov:74,look:.sun(12)),
        Vantage(id:"orbit",name:"Orbit",blurb:"Four hundred kilometres up, same weather",icon:"globe",kind:.orbit,height:410,pitch:-17,fov:62,look:.offshore(35)),
    ]
}

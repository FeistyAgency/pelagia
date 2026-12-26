import Foundation
import simd

enum Paths {
    static let resourceDir: URL = { if let r=Bundle.main.resourceURL, FileManager.default.fileExists(atPath:r.appendingPathComponent("spots.json").path) { return r }; let exe=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent(); for p in ["../Resources","Resources","."] { let u=exe.appendingPathComponent(p).standardizedFileURL; if FileManager.default.fileExists(atPath:u.appendingPathComponent("spots.json").path) { return u } }; return exe }()
    static func resource(_ n: String)->URL? { let u=resourceDir.appendingPathComponent(n); return FileManager.default.fileExists(atPath:u.path) ? u:nil }
}

enum Water { // absorption, backscatter (per metre), subsurface strength
    static func optics(_ s: String,_ coast: Bool)->(SIMD3<Float>,SIMD3<Float>,Float) {
        if !coast { return (SIMD3(0.34,0.056,0.028),SIMD3(0.0012,0.0026,0.0036),0.060) }
        switch s { case "coral","reef": return (SIMD3(0.36,0.062,0.030),SIMD3(0.0028,0.0066,0.0098),0.075)
        case "gold": return (SIMD3(0.38,0.076,0.052),SIMD3(0.0030,0.0080,0.0092),0.070)
        case "dark": return (SIMD3(0.38,0.080,0.060),SIMD3(0.0028,0.0070,0.0078),0.062)
        default: return (SIMD3(0.42,0.098,0.092),SIMD3(0.0032,0.0076,0.0070),0.055) } }
    static func silt(_ s: String)->Float { switch s { case "coral": return 0.10; case "reef": return 0.18; case "gold": return 0.7; case "dark": return 0.6; default: return 1.0 } }
    static func sand(_ s: String)->SIMD3<Float> { switch s { case "coral": return SIMD3(0.66,0.57,0.43); case "reef": return SIMD3(0.60,0.50,0.365); case "gold": return SIMD3(0.56,0.43,0.28); case "dark": return SIMD3(0.17,0.150,0.135); default: return SIMD3(0.40,0.36,0.30) } }
}

final class World {
    var spot: Spot { didSet { climate=Climate(spot); from=nil; jump=true } }
    private(set) var climate: Climate
    var mood = Mood.live { didSet { if mood != oldValue { begin() } } }
    var custom: SeaState? { didSet { begin() } }          // set by the director or by live buoy data
    var vantage=Vantage.all[0] { didSet { jump=true; camY=nil } }
    var provider: ((Double,SeaState)->SeaState?)?
    func ease() { begin() }
    var timeScale=1.0, anchorWall=0.0, anchorSky=0.0      // sky clock = anchorSky + (wall-anchorWall)*timeScale
    private var from: SeaState?, blendStart=0.0; let blendLen=22.0
    private(set) var state=SeaState(), tide=0.0, jump=true
    private var cloudOff=SIMD2<Double>(0,0), lastWall=0.0, camY: Float?, camRoll=SIMD2<Float>(0,0), lastSpec = -1e9, wallNow=0.0
    private var s0wind=5.0,flash=0.0, boltAz=0.0, boltD=8.0, boltSeed=0.0, boltVis=0.0, nextBolt=0.0
    init(_ s: Spot) { spot=s; climate=Climate(s) }
    struct Snapshot { let spot: Spot,climate: Climate,state: SeaState,living: Bool,sky: Double }
    /// everything the menus and monitor need, copied so they never share memory with the renderer
    func snapshot()->Snapshot { Snapshot(spot:spot,climate:climate,state:state,living:mood == .live&&custom==nil,sky:skyNow) }
    private(set) var skyNow=Date().timeIntervalSince1970

    func skyTime(_ wall: Double)->Double { anchorSky==0 && timeScale==1 ? wall : anchorSky+(wall-anchorWall)*timeScale }
    func setClock(offsetTo t: Double?,scale: Double,wall: Double) { let cur=skyTime(wall); if t==nil && scale==1 { anchorSky=0; anchorWall=0; timeScale=1 } else { anchorSky=t ?? cur; anchorWall=wall; timeScale=scale }; jump=true }
    private func begin() { from=state; blendStart=wallNow }
    private var memo: (t0: Double,a: SeaState,b: SeaState,place: String)?; private var gust=0.0; var skew=0.0; private(set) var sunY: Float=0
    func target(_ t: Double)->SeaState { let b: SeaState; if timeScale>1 { b=climate.at(t) } else { // two samples ten seconds apart, blended every frame: smooth and nearly free
            if let m=memo,m.place==spot.name,t>=m.t0,t<m.t0+10 { b=SeaState.lerp(m.a,m.b,(t-m.t0)/10) } else { let c=(memo != nil&&memo!.place==spot.name&&abs(memo!.t0+10-t)<1) ? memo!.b:climate.at(t); let t0=(memo != nil&&abs(memo!.t0+10-t)<1) ? memo!.t0+10:t; memo=(t0,c,climate.at(t0+10),spot.name); b=SeaState.lerp(c,memo!.b,clampd((t-t0)/10,0,1)) } }; if let c=custom { return c }; if mood == .live,let l=provider?(t,b) { return l }; return mood.state(b,facing:spot.facing) }

    // ── spectra ──
    static func jonswap(_ w: Double,_ wp: Double,_ g: Double)->Double { let s=w<=wp ? 0.07:0.09; let r=exp(-pow(w-wp,2)/(2*pow(s*wp,2))); return 9.80665*9.80665/pow(w,5)*exp(-1.25*pow(wp/w,4))*pow(g,r) }
    static let kmin=F4(0.0015,0.092,0.58,3.4),kmax=F4(0.092,0.58,3.4,72)
    struct Sys { var hs: Double,tp: Double,toward: Double,spread: Double,swell: Bool }
    func spectrum(_ s: SeaState,t: Double)->(SpecU,[Double]) {
        var u=SpecU(); u.L=Renderer.L; u.kmin=Self.kmin; u.kmax=Self.kmax
        var sys=[Sys(hs:s.seaHs,tp:s.seaTp,toward:s.windDir+180,spread:9.5,swell:false)]; for w in s.swells { sys.append(Sys(hs:w.hs,tp:w.tp,toward:w.dir+180,spread:w.spread*(vantage.kind == .coast||vantage.kind == .aerial ? 0.12:1),swell:true)) }
        // capillary-gravity ripples answer the wind in seconds, long before the sea does
        let rip=max(0,s.wind-0.6); let near=vantage.kind == .coast||vantage.kind == .aerial; sys.append(Sys(hs:0.0125*pow(rip,0.55)+(near ? 0.020:0.003),tp:0.98+0.03*rip,toward:s.windDir+180,spread:3.2,swell:false))
        var mss=[0.0,0.0,0.0,0.0]; var parts=[Part]()
        for y in sys { let wp=2*Double.pi/y.tp,gam=y.swell ? 5.5:2.4,cut=y.swell ? 2.6:1e6; var m0=0.0; var w=wp*0.5; let hi=y.swell ? wp*2.6:max(wp*9,6.0); var rows=[(Double,Double,Double)]()
            while w<hi { let dw=w*0.018; var e=Self.jonswap(w,wp,gam); if y.swell { let x=clampd((2.6-w/wp)/(2.6*0.25),0,1); e *= x*x*(3-2*x) }; m0+=e*dw; rows.append((w,e,dw)); w+=dw }
            let A=m0>0 ? y.hs*y.hs/16/m0:0; if !y.swell { while w<26 { let dw=w*0.03; rows.append((w,Self.jonswap(w,wp,gam),dw)); w+=dw } }
            for (w,e,dw) in rows { let k=w*w/9.80665; let kk=k/(1+k*k/(370*370)*0.9); for c in 0..<4 where Float(kk)>=Self.kmin[c]&&Float(kk)<Self.kmax[c] { mss[c]+=kk*kk*e*A*dw } }
            let a=(y.toward-spot.facing)*Astro.rad; parts.append(Part(a:F4(Float(wp),Float(gam),Float(A),Float(y.spread)),b:F4(Float(cos(a)),Float(sin(a)),Float(cut),y.swell ? 1:0))) }
        u.p=(parts[0],parts[1],parts[2],parts[3],parts[4])
        // today's sea dissolves into tomorrow's: random phases rotate between two daily seeds, variance unchanged
        let day=t/86400,d=floor(day),f=(day-d)*Double.pi/2; u.misc=F4(Float(cos(f)),Float(sin(f)),vantage.kind == .coast||vantage.kind == .aerial ? 1:0,0); let i=Int64(d); u.seed=SIMD2(UInt32(Hash.u(i,climate.seed)*4e9),UInt32(Hash.u(i+1,climate.seed)*4e9)); return (u,mss)
    }
    static func zscore(_ p: Double)->Double { // upper-tail quantile (Acklam-lite)
        let q=clampd(p,1e-9,0.499),t=sqrt(-2*log(q)); return t-(2.515517+0.802853*t+0.010328*t*t)/(1+1.432788*t+0.189269*t*t+0.001308*t*t*t) }

    static func shoreX(_ tide: Double)->Double { var x=125.0; while x > -70,bedMean(x,tide)<tide { x-=0.25 }; return x }   // where the sea meets the sand right now
    static func bedMean(_ x: Double,_ tide: Double)->Double {
        if x<0 { let u = -x; let b=0.052*u; let w=smooth(22,38,u); return mix(b,2.6+0.018*(u-30),w) }
        var b = -0.135*pow(x+0.35,0.6667)+0.067-0.045*x*exp(-x/14); let a=x-22.0,c=x-60.0; let i=exp(-pow(a/(a<0 ? 7:12),2)),o=exp(-pow(c/(c<0 ? 12:22),2)); b+=0.7*clampd(tide-0.56-b,0,1.5)*i; b+=0.7*clampd(tide-1.30-b,0,1.5)*o; return b }

    /// Fill the frame uniforms. Returns clamped dt for the simulation.
    @discardableResult func update(_ r: Renderer,wall: Double,aspect: Float)->Double {
        wallNow=wall; let dt=lastWall==0 ? 1/30.0 : clampd(wall-lastWall,0.001,0.1); let real=lastWall==0 ? 0:min(5,wall-lastWall); lastWall=wall; let t=skyTime(anchorSky==0 ? wall+skew:wall); skyNow=t; gust=(gust+s0wind*0.8*real).truncatingRemainder(dividingBy:39900); r.u.drift.x=Float(gust)
        var s=target(t); if let f=from { let k=(wall-blendStart)/blendLen; if k>=1 { from=nil } else { s=SeaState.lerp(f,s,smooth(0,1,k)) } }; state=s; s0wind=s.wind; tide=spot.tideHeight(t)
        let d=Astro.j2000Days(t),sun=Astro.altAz(Astro.sun(d),d:d,lat:spot.lat,lon:spot.lon),moon=Astro.altAz(Astro.moon(d),d:d,lat:spot.lat,lon:spot.lon,parallax:true),il=Astro.illum(d)
        let sv=Astro.world(alt:sun.alt,az:sun.az,facing:spot.facing),mv=Astro.world(alt:moon.alt,az:moon.az,facing:spot.facing)
        let v=vantage; let a=(s.windDir+180-spot.facing)*Astro.rad; let wd=SIMD2<Double>(cos(a),sin(a))
        r.u.tick.x=UInt32(truncatingIfNeeded:Int64((wall*4096).rounded())); r.u.tick.z=UInt32(Astro.bright.count)
        sunY=sv.y; let night=1-smooth(-0.21,-0.075,Double(sv.y))
        r.u.sun=F4(sv,1); r.u.moon=F4(mv,Float(0.0011*pow(il.frac,1.4)*smooth(-0.06,0.05,Double(mv.y)))); r.u.moonB=F4(0.88,0.94,1.12,Float(il.frac))
        r.u.wind=F4(Float(wd.x),Float(wd.y),Float(s.wind),Float(s.gust))
        // cloud drift integrates the wind, so it never repeats and never jumps
        let cw=0.004+s.wind*0.0013; cloudOff+=wd*cw*real*(timeScale<=1 ? 1:min(timeScale*0.25,60)); let wrap=2990.0; let base=SIMD2<Double>((t/86400*137.5).truncatingRemainder(dividingBy:wrap),(t/86400*61.7).truncatingRemainder(dividingBy:wrap))
        _=base; let key=climate.seed%1000; r.u.cloud2=F4(Float(s.cirrus),Float(cloudOff.x+Double(key)*0.37+Double(Int64(t/86400)%500)*0),Float(cloudOff.y+Double(key)*0.11),Float(s.rain))
        r.u.cloud=F4(Float(s.cloud),Float(s.density),Float(s.base),Float(s.top)); r.u.ctime.z=Float(cw*(timeScale<=1 ? 1:min(timeScale*0.25,60))); r.u.ctime.w=Float(night)
        // spectrum refresh
        if wall-lastSpec>(timeScale<=1&&from==nil ? 3.0:0.08)||jump { lastSpec=wall; let (sp,mss)=spectrum(s,t:t); r.specU=sp; r.specDirty=true; let W=0.13*(1-exp(-4*3.84e-6*pow(max(0,s.wind-0.5),3.41)/0.13))
            let share=[0.0,0.75,0.85,0.0]; var th=F4(); for c in 0..<4 { th[c]=share[c]==0||s.wind<3.5 ? -20:Float(1-1.05*sqrt(mss[c])*Self.zscore(W*share[c])) }
            r.u.foamThr=th; for c in 0..<4 { r.u.mssv[c]=Float(mss[c]) }; let cm=0.0006+0.0050*s.wind*smooth(0.5,7,s.wind); r.u.sea.w=Float(max(0.00005+0.00016*s.wind,(cm-mss.reduce(0,+))*0.5)) }
        r.u.sea.x=Float(tide); r.u.sea.y=Float(s.hs); r.u.sea.z=1.05; r.u.L=Renderer.L
        let (ab,bb,ss)=Water.optics(spot.sand,v.kind == .coast||v.kind == .aerial); let stir=0.55*smooth(4,11,s.wind)+0.25*s.rain+0.20*smooth(0.8,2.5,s.hs); r.u.absorb=F4(ab,min(1.25,Water.silt(spot.sand)+Float(stir)*(v.kind == .coast&&v.height<5 ? 1:0.35))); /* wind, rain and surf lift the sand */ r.u.scatter=F4(bb,ss)
        lightning(s,wall:wall,heading:Double(r.u.fwd.w)); let veil=(1-0.86*smooth(8,19,s.wind))*smooth(0.62,0.97,s.cloud)*smooth(-0.05,0.25,Double(sv.y))*(v.kind == .orbit||v.kind == .under ? 0:1); r.u.air=F4(Float(s.haze),Float(s.fog),Float(v.ev*(1+2.7*veil)),Float(flash/(1+5*veil))); r.viewScale=v.kind == .under ? 0.5:(v.kind == .aerial||v.kind == .orbit ? 0.74:1); r.u.vp.w=Float(0.06+0.52*veil); r.u.vp.z=Float(1-0.93*max(smooth(0.66,0.95,s.cloud),smooth(0.1,0.5,s.rain))) /* how much of the sun gets through */; r.u.bolt=F4(Float(boltAz),Float(boltD),Float(boltSeed),Float(boltVis))
        let (x,y,z)=Astro.starRows(d,lat:spot.lat,lon:spot.lon,facing:spot.facing); r.u.sky3x=F4(x,0); r.u.sky3y=F4(y,Float(Int64(t/86400)%97)); r.u.sky3z=F4(z,0)
        let coast0=v.kind == .coast||v.kind == .aerial; r.u.look=F4(0.22,0.010,(coast0 ? 1.08-0.20*Float(smooth(0.55,0.95,s.cloud)):1.04)-0.30*Float(smooth(0.03,-0.03,Double(sv.y))),1.06); r.u.sand=F4(Water.sand(spot.sand),Float(v.kind.rawValue))
        let coast=v.kind == .coast||v.kind == .aerial; r.u.swe=F4(-64,-Float(Renderer.nz)*Renderer.dx/2,Renderer.dx,coast ? 1:0); r.u.swe2=F4(Float(Renderer.nx),Float(Renderer.nz),-64+Float(Renderer.nx)*Renderer.dx-62,Float(mix(1.22,0.78,smooth(1.1,2.6,s.hs))))   // small swell steepens as it shoals
        camera(r,v,s,wall:wall,dt:real,aspect:aspect,sun:sun,moon:moon,wd:wd); if jump { r.needsCloudReset=true; jump=false }; return dt
    }
    private func lightning(_ s: SeaState,wall: Double,heading: Double) {
        if s.lightning>0.05 { if nextBolt==0 { nextBolt=wall+3 }; if wall>nextBolt { let k=Int64(wall*10); boltAz=heading+(Hash.u(k,3)-0.5)*1.5; boltD=4+Hash.u(k,4)*14; boltSeed=Hash.u(k,5)*500; boltVis=Hash.u(k,6)<0.55 ? 1:0; flash=1; nextBolt=wall+2.5+(-log(max(1e-3,Hash.u(k,7))))*14/s.lightning } } else { nextBolt=0 }
        if flash>0 { let since=wall-(lastFlash ?? wall); if lastFlash==nil { lastFlash=wall }; let f=exp(-since*7)+0.8*exp(-pow((since-0.16)/0.035,2))+0.5*exp(-pow((since-0.31)/0.05,2)); flash=f*0.22; boltVis=boltVis>0 ? min(1,f):0; if since>0.9 { flash=0; boltVis=0; lastFlash=nil } }
    }
    private var lastFlash: Double?,shoreS: Double?,shoreT = -99.0
    private func camera(_ r: Renderer,_ v: Vantage,_ s: SeaState,wall: Double,dt: Double,aspect: Float,sun: (alt: Double,az: Double),moon: (alt: Double,az: Double),wd: SIMD2<Double>) {
        var psi=0.0,pit=v.pitch*Astro.rad; let tm=wall.truncatingRemainder(dividingBy:84000)
        switch v.look { case .offshore(let o): psi=o*Astro.rad
        case .into(let o): psi=atan2(-wd.y,-wd.x)+o*Astro.rad
        case .sun(let o): let useMoon=sun.alt < -0.16&&moon.alt > -0.05; psi=((useMoon ? moon.az:sun.az)-spot.facing*Astro.rad)+o*Astro.rad; let alt=useMoon ? moon.alt:sun.alt; if v.kind == .open { pit=clampd(alt*0.42-0.012,-0.02,0.062) } }
        let breathe=sin(tm*2*Double.pi/47)*0.0016+sin(tm*2*Double.pi/29+1)*0.0009; psi+=breathe; pit+=breathe*0.4
        let thx=Float(tan(v.fov/2*Astro.rad)); let landscape=aspect>=1; let tx=landscape ? thx:thx*max(aspect,0.45)*1.2,ty=tx/aspect
        var pos=SIMD3<Double>(v.x,v.height,0); let hs=Double(r.surfaceHeight()),sl=r.surfaceSlope(); var roll: Float=0
        switch v.kind {
        case .coast: if v.id=="beach" { if shoreT != tide { let n=Self.shoreX(tide); shoreT=tide; shoreS=shoreS==nil||jump ? n:shoreS!+(n-shoreS!)*min(1,dt*0.02) }; pos.x=shoreS!-4.0; pos.y=max(tide,Self.bedMean(pos.x,tide))+v.height } else if v.id=="shore" { if shoreS==nil||jump||shoreT != tide { let n=Self.shoreX(tide); shoreT=tide; shoreS=shoreS==nil||jump ? n:shoreS!+(n-shoreS!)*min(1,dt*0.02) }; pos.x=shoreS!-19; pos.y=Self.bedMean(pos.x,tide)+v.height } else { pos.y+=tide*0.3 }
        case .aerial: pos.x=v.x-tide*7; pos.y=v.height+tide
        case .open: let want=max(v.height+0.25*s.hs,Double(hs)+2.2+0.15*s.hs)+tide; let k=1-exp(-dt*0.9); camY=camY==nil||dt==0 ? Float(want):camY!+(Float(want)-camY!)*Float(k); pos.y=Double(camY!)
            if v.id=="bridge" { let k=Float(1-exp(-dt*0.55)); let dir=SIMD2<Float>(Float(cos(psi)),Float(sin(psi))); let lon=dot(sl,dir),lat=sl.y*dir.x-sl.x*dir.y; camRoll+=(SIMD2(lon,lat)-camRoll)*k; pit+=Double(camRoll.x)*0.16; roll=camRoll.y*0.16 }
        case .water: let want=Float(hs+v.height+0.05*s.hs+tide); let k=Float(1-exp(-dt*7)); camY=camY==nil||dt==0 ? want:max(camY!+(want-camY!)*k,want-0.28); pos.y=Double(camY!); let k2=Float(1-exp(-dt*1.6)); let dir=SIMD2<Float>(Float(cos(psi)),Float(sin(psi))); camRoll+=(SIMD2(dot(sl,dir),sl.y*dir.x-sl.x*dir.y)-camRoll)*k2; pit+=Double(camRoll.x)*0.38; roll=camRoll.y*0.30
        case .under: pos.y=tide+v.height+sin(tm*0.31)*0.12
        case .orbit: break }
        var f=SIMD3<Double>(cos(pit)*cos(psi),sin(pit),cos(pit)*sin(psi)),rt=SIMD3<Double>(-sin(psi),0,cos(psi)); var up=simd_cross(rt,f); var gridUp=SIMD3<Double>(0,1,0)
        if v.kind == .orbit { let th=wall.truncatingRemainder(dividingBy:5580)/5580*2*Double.pi; let inc=0.9; let e1=SIMD3<Double>(1,0,0),e2=SIMD3<Double>(0,cos(inc),sin(inc)); gridUp=e1*cos(th)+e2*sin(th); let fw = -e1*sin(th)+e2*cos(th); let side=simd_cross(fw,gridUp); let h=simd_normalize(fw*cos(psi)+side*sin(psi)); f=simd_normalize(h*cos(pit)+gridUp*sin(pit)); rt=simd_normalize(simd_cross(h,gridUp)); up=simd_cross(rt,f); pos=SIMD3(0,0,0) }
        if roll != 0 { let c=Double(cos(roll)),n=Double(sin(roll)); let a=rt*c+up*n,b=up*c-rt*n; rt=a; up=b }
        let ff=SIMD3<Float>(f),rr=SIMD3<Float>(rt),uu=SIMD3<Float>(up); let near: Float=v.kind == .water ? 0.05:0.25
        r.u.viewProj=simd_float4x4(rows:[F4(rr/tx,0),F4(uu/ty,0),F4(0,0,0,near),F4(ff,0)])
        r.u.cam=F4(SIMD3<Float>(pos),Float(tm)); r.u.right=F4(rr,tx); r.u.up=F4(uu,ty); r.u.fwd=F4(ff,Float(psi))
        // fit the mesh to what the lens can see
        var ha: Float=0,rmin=Float(v.rmin); var elMax: Float=0; for c in [SIMD2<Float>(-1,-1),SIMD2(1,-1),SIMD2(1,1),SIMD2(0,1),SIMD2(0,-1)] { let d=simd_normalize(ff+rr*c.x*tx+uu*c.y*ty); let fh=d.x*Float(cos(psi))+d.z*Float(sin(psi)),sh=d.z*Float(cos(psi))-d.x*Float(sin(psi)); ha=max(ha,abs(atan2(sh,fh))); elMax=max(elMax,asin(d.y)); if c==SIMD2(0,-1),d.y < -0.01 { let ground=v.kind == .coast ? Float(pos.y)-Float(max(tide,Self.bedMean(pos.x,tide))):Float(pos.y-tide); rmin=max(0.25,max(0.3,ground-Float(s.hs)*0.7)/tan(asin(-d.y))*0.62) } }
        if v.kind == .aerial { r.u.grid=F4(1,Float(pos.y)*tx*1.12+4,Float(pos.y)*ty*1.12+4,0); r.u.grid2=F4(Float(r.quality.cols),Float(r.quality.rows),Float(pos.x),Float(pos.z)) }
        else if v.kind == .orbit { r.u.grid2=F4(SIMD3<Float>(gridUp),Float(v.height)) }
        else { let hor=Float(sqrt(2*7.4e6*max(1,pos.y-tide))); r.u.grid=F4(0,rmin,hor*1.12+9000,min(Float.pi,ha*1.05+0.10)); r.u.grid2=F4(Float(r.quality.cols),Float(r.quality.rows),0,0) }
        r.u.cview=F4(min(2*Float.pi,2*ha+0.30),0,min(1.45,max(0.25,elMax+0.10)),r.u.cview.w)
    }
}

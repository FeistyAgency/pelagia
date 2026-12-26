import Foundation
import Metal
import QuartzCore
import CWeb

/// The page's side of the app: what App.swift does for a desktop, done for a browser tab.
/// Astro, Weather, World, Renderer, Live and Report are the Mac app's own files, compiled as they are.
@MainActor final class Site {
    static var it: Site!
    let r: Renderer,world: World,feed=LiveFeed(); var asp: Float=1.6,size=SIMD2<Int32>(0,0),format=MTLPixelFormat.bgra8Unorm
    var mode="now",warmed=0.0,warmEnd=0.0,limit=0.0,settled=false,clock=0.0,lastReport=0.0
    init(eco: Bool) throws {
        r=try Renderer(MTLCreateSystemDefaultDevice()!,quality:eco ? .eco:.balanced); world=World(Spot.all.first{$0.name=="Uluwatu"}!); world.vantage=Vantage.all.first{$0.id=="beach"}!
        world.provider={[unowned self] t,b in self.feed.state(self.world.spot,t,base:b)}
    }
    var now: Double { Date().timeIntervalSince1970 }
    func fetch() { feed.fetch(world.spot){[unowned self] in self.world.ease(); self.lastReport=0} }
    func fit(_ w: Int32,_ h: Int32) { if size==SIMD2(w,h) {return}; size=SIMD2(w,h); asp=Float(w)/Float(h); r.resize(Int(w),Int(h)) }

    // ── let the surf zone fill with real waves before anyone sees it ──
    func settle() { settled=false; let n=now; world.skew=0; warmed=n-38; warmEnd=n; limit=CACurrentMediaTime()+4; r.dropSurf() }
    func warm(_ steps: Int32)->Double {
        let dt=1/15.0; for _ in 0..<steps where warmed<warmEnd { world.update(r,wall:warmed,aspect:asp); r.step(dt:dt,now:warmed,coast:true); warmed+=dt }
        if warmed>=warmEnd||CACurrentMediaTime()>limit { clock=max(now,clock); r.needsCloudReset=true; settled=true; return 1 }; return 1-(warmEnd-warmed)/38
    }

    // ── pacing: the sea moves on by exactly as long as each frame stays up ──
    private static let ladder: [(Float,Int)]=[(1,2),(0.85,2),(0.70,2),(0.70,3),(0.55,3),(0.55,4),(0.45,4)]
    private var beat=1/60.0,shown=0.0,seen=0.0,rung=0,base=2,late=0,frames=0,judged=0.0,climbed=0.0,patience=6.0,easy=0,deltas=[Double](),ms=0.0
    private var hold: Double { Double(max(base,Self.ladder[rung].1))/60 }
    func frame(_ t: Double)->Bool {
        let d=t-seen; seen=t; if d>0.002,d<0.05 { deltas.append(d); if deltas.count>=40 { beat=deltas.sorted()[12]; deltas=[] } }
        guard settled,r.ring.free>0 else { return false }; if shown==0||t-shown>0.5 { shown=t-hold; judged=t; late=0; frames=0 }
        let due=max(hold,beat); if t-shown<due-beat*0.5 {return false}; let step=max(1,((t-shown)/beat).rounded())*beat; if step>due+beat*0.6 { late+=1 }; frames+=1; shown=t
        steer(t); clock+=step; let real=now-clock; if abs(real-world.skew)>2 { world.skew=real }
        let want=Self.ladder[rung].0; if abs(want-r.dyn)>0.001 { r.setDyn(want<r.dyn ? max(want,r.dyn-0.03):min(want,r.dyn+0.004)) }
        var z=(Int32(0),Int32(0)); let id=withUnsafeMutablePointer(to:&z){$0.withMemoryRebound(to:Int32.self,capacity:2){web_canvas($0)}}; fit(z.0,z.1)
        r.ring.wait(); let sdt=world.update(r,wall:clock,aspect:asp); r.draw(dt:sdt,now:clock,targets:[(MTLTexture(id:id,format:format,width:Int(z.0),height:Int(z.1)),nil)]){[r] in r.ring.signal()}
        if t-lastReport>20 { lastReport=t; report(); fetch() }; return true
    }
    /// when the page can't keep up, give away sharpness first and frame rate second; when it has room to spare, run at sixty
    private func steer(_ t: Double) {
        ms=ms==0 ? r.gpuMs:ms*0.9+r.gpuMs*0.1; guard t-judged>0.5 else {return}; judged=t; let room=hold*1000; let bad=late>=2||ms>room*0.85; late=0; frames=0
        if bad { easy=0; if t-climbed<12 { patience=min(90,patience*2) }; if base==1 { base=2 } else { rung=min(Self.ladder.count-1,rung+1) }; climbed=t; ms=0; return }
        easy=ms<room*0.45 ? easy+1:0; guard Double(easy)*0.5>patience else {return}
        if rung>0 { rung -= 1; climbed=t; easy=0; ms=0 } else if base==2,ms<6.5 { base=1; climbed=t; easy=0; ms=0 }
    }

    func time(_ m: String) { mode=m; let n=max(clock,now); let lon=world.spot.lon*240,mid=((n+lon)/86400).rounded(.down)*86400-lon; let rs=Astro.riseSet(n,lat:world.spot.lat,lon:world.spot.lon)
        switch m { case "sunrise": world.setClock(offsetTo:(rs.rise ?? mid+6*3600)+900,scale:0,wall:n); case "midday": world.setClock(offsetTo:mid+11.2*3600,scale:0,wall:n); case "golden": world.setClock(offsetTo:(rs.set ?? mid+18*3600)-1500,scale:0,wall:n); case "dusk": world.setClock(offsetTo:(rs.set ?? mid+18*3600)+540,scale:0,wall:n); case "night": world.setClock(offsetTo:mid+22.5*3600,scale:0,wall:n); default: world.setClock(offsetTo:nil,scale:1,wall:n) }; settle(); lastReport=0 }
    /// how high the sun is over Uluwatu this minute
    var sunNow: Double { let d=Astro.j2000Days(now); return Astro.altAz(Astro.sun(d),d:d,lat:world.spot.lat,lon:world.spot.lon).alt/Astro.rad }
    func report() { let p=Report(world.snapshot(),t:world.skyNow); let q=Report.zone(world.spot); let f=DateFormatter(); f.timeZone=q; let live=feed.has(world.spot)
        web_say(1,Double(world.sunY),"{\"hs\":\(Self.n(p.hs)),\"tp\":\(Self.n(p.tp)),\"dir\":\"\(Report.compass(p.dir))\",\"wind\":\(Self.n(p.wind*1.944)),\"windDir\":\"\(Report.compass(p.windDir))\",\"tide\":\(Self.n(p.tide)),\"rising\":\(p.rising),\"sst\":\(Self.n(p.sst)),\"rating\":\"\(p.rating)\",\"phrase\":\"\(p.phrase)\",\"clock\":\"\(f.string(from:Date(timeIntervalSince1970:world.skyNow)))\",\"live\":\(live),\"mode\":\"\(mode)\"}") }
    static func n(_ x: Double)->String { String(format:"%.2f",x) }
    var stats: String { "{\"gpu\":\(Self.n(ms)),\"rung\":\(rung),\"hold\":\(max(base,Self.ladder[rung].1)),\"beat\":\(Self.n(beat*1000)),\"dyn\":\(Self.n(Double(r.dyn)))}" }
}

@_cdecl("site_start") @MainActor public func siteStart(_ w: Int32,_ h: Int32,_ eco: Int32,_ rgba: Int32) { cweb_start(); do { let s=try Site(eco:eco != 0); Site.it=s; s.format=rgba != 0 ? .rgba8Unorm:.bgra8Unorm; s.fit(w,h); s.fetch(); s.settle() } catch { web_say(9,0,"\(error)") } }
@_cdecl("site_warm") @MainActor public func siteWarm(_ n: Int32)->Double { Site.it.warm(n) }
@_cdecl("site_frame") @MainActor public func siteFrame(_ t: Double)->Int32 { cweb_drain(); return Site.it.frame(t) ? 1:0 }
@_cdecl("site_sun") @MainActor public func siteSun()->Double { Site.it.sunNow }
@_cdecl("site_time") @MainActor public func siteTime(_ m: Int32) { Site.it.time(["now","sunrise","midday","golden","dusk","night"][Int(m)]) }
@_cdecl("site_report") @MainActor public func siteReport() { Site.it.report(); web_say(2,0,Site.it.stats) }
@_cdecl("site_alloc") public func siteAlloc(_ n: Int32)->UnsafeMutableRawPointer { .allocate(byteCount:Int(n),alignment:16) }
@_cdecl("site_done") public func siteDone(_ k: Int32,_ a: Double,_ b: Double) { MTLCommandBuffer.finished(k,a,b) }
@_cdecl("site_loaded") public func siteLoaded(_ k: Int32,_ p: UnsafeMutableRawPointer?,_ n: Int32) { URLSession.loaded(k,p.map{Data(bytes:$0,count:Int(n))}); p?.deallocate(); cweb_drain() }

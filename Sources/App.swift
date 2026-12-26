import AppKit
import SwiftUI
import Metal
import QuartzCore
import ServiceManagement
import IOKit.ps

final class SeaView: NSView {
    let sea=CALayer(), veil=CALayer(), picture=PictureLayer()
    init(_ f: NSRect,_ dev: MTLDevice) { super.init(frame:f); wantsLayer=true; layer!.backgroundColor=NSColor.black.cgColor; sea.isOpaque=true; sea.contentsGravity = .resizeAspectFill; sea.masksToBounds=true; sea.minificationFilter = .trilinear; layer!.addSublayer(sea); veil.backgroundColor=NSColor.black.cgColor; veil.opacity=1; layer!.addSublayer(veil); picture.isHidden=true; layer!.addSublayer(picture); fit() }
    required init?(coder: NSCoder) { fatalError() }
    func fit() { CATransaction.begin(); CATransaction.setDisableActions(true); sea.frame=bounds; veil.frame=bounds; CATransaction.commit() }
    /// output size: finer than the panel's own pixels, so the desktop's scaling has detail to work with
    var pixels: SIMD2<Int> { let s=window?.backingScaleFactor ?? 2; let full=Double(bounds.width*s),k=min(1,Double(Self.nativeWidth(window?.screen))*1.25/max(1,full)); return SIMD2(Int(full*k)/2*2,Int(Double(bounds.height*s)*k)/2*2) }
    /// real panel pixels: scaled display modes report far more than the glass can show
    static func nativeWidth(_ s: NSScreen?)->CGFloat { guard let n=s?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,let all=CGDisplayCopyAllDisplayModes(n,nil) as? [CGDisplayMode] else {return 1e6}; let nat=all.filter{$0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0}.map(\.pixelWidth).max(); return CGFloat(nat ?? 1_000_000) }
    override func layout() { super.layout(); fit() }
    func fade(_ to: Float,_ d: Double) { let a=CABasicAnimation(keyPath:"opacity"); a.fromValue=veil.presentation()?.opacity ?? veil.opacity; a.toValue=to; a.duration=d; a.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut); veil.opacity=to; veil.add(a,forKey:"o") }
}
final class Stage { let window: NSWindow,view: SeaView,hud: NSHostingView<MonitorView>,screen: NSScreen
    init(_ s: NSScreen,_ dev: MTLDevice,_ m: MonitorModel) { screen=s; window=NSWindow(contentRect:s.frame,styleMask:.borderless,backing:.buffered,defer:false); window.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopWindow))); window.collectionBehavior=[.canJoinAllSpaces,.stationary,.ignoresCycle,.fullScreenNone]; window.ignoresMouseEvents=true; window.isReleasedWhenClosed=false; window.hasShadow=false; window.backgroundColor = .black; window.isOpaque=true; window.canHide=false; window.title="Pelagia"
        view=SeaView(NSRect(origin:.zero,size:s.frame.size),dev); hud=NSHostingView(rootView:MonitorView(m:m)); window.contentView=view; view.addSubview(hud); window.setFrame(s.frame,display:true); window.orderFrontRegardless(); view.fit(); place() }
    func picture(_ u: URL?,_ k: Double,_ anim: Bool) { let v=screen.visibleFrame,f=screen.frame; view.picture.show(u,in:v.offsetBy(dx:-f.minX,dy:-f.minY),size:k,scale:window.backingScaleFactor,animated:anim) }
    func place() { let z=hud.fittingSize,v=screen.visibleFrame,f=screen.frame; hud.frame=NSRect(x:v.minX-f.minX+26,y:v.minY-f.minY+24,width:max(z.width,10),height:max(z.height,10)) } }

final class AppDelegate: NSObject,NSApplicationDelegate,NSMenuDelegate {
    let set=Settings.shared,dev=MTLCreateSystemDefaultDevice()!,model=MonitorModel(),feed=LiveFeed(); var r: Renderer!,world: World!,stages=[Stage](),loop=RenderLoop(),item: NSStatusItem!; var asleep=false,paused=false,fps=30,stopped=false,tick: Timer?,lastLog=0.0,lastDrift=Date().timeIntervalSince1970,lastReport=0.0,visible=1.0,eco=false,wish: NSPanel?,wishField: NSTextField?
    func applicationDidFinishLaunching(_ n: Notification) {
        do { r=try Renderer(dev,quality:quality()) } catch { let a=NSAlert(); a.messageText="Pelagia couldn’t start its renderer"; a.informativeText="\(error)"; a.runModal(); NSApp.terminate(nil); return }
        world=World(set.spot); world.mood=set.mood; world.vantage=Vantage.all.first{$0.id==set.view} ?? Vantage.all[0]; loop.onFrame={[weak self] t in self?.frame(t)}; world.provider={[weak self] t,b in guard let s=self,s.set.live else {return nil}; return s.feed.state(s.world.spot,t,base:b)}; applyTime()
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength); let im=NSImage(systemSymbolName:"water.waves",accessibilityDescription:"Pelagia"); im?.isTemplate=true; item.autosaveName="Pelagia"; item.isVisible=true; item.button?.image=im; if let b=item.button { let d=DropView(frame:b.bounds); d.autoresizingMask=[.width,.height]; d.onDrop={[weak self] u in self?.usePicture(u)}; b.addSubview(d) }; let m=NSMenu(); m.delegate=self; m.autoenablesItems=false; item.menu=m
        build(); let ws=NSWorkspace.shared.notificationCenter; for (x,v) in [(NSWorkspace.screensDidSleepNotification,true),(NSWorkspace.screensDidWakeNotification,false),(NSWorkspace.sessionDidResignActiveNotification,true),(NSWorkspace.sessionDidBecomeActiveNotification,false)] { ws.addObserver(forName:x,object:nil,queue:.main){[weak self] _ in self?.asleep=v; self?.govern()} }
        let dc=DistributedNotificationCenter.default(); dc.addObserver(forName:.init("com.apple.screenIsLocked"),object:nil,queue:.main){[weak self] _ in self?.asleep=true; self?.govern()}; dc.addObserver(forName:.init("com.apple.screenIsUnlocked"),object:nil,queue:.main){[weak self] _ in self?.asleep=false; self?.govern()}
        NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in self?.build()}
        tick=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in self?.second()}; tick?.tolerance=0.3; if set.live { feed.fetch(world.spot){[weak self] in self?.sync{self?.world.ease()}} }; settle()
        if CommandLine.arguments.contains("--tour") { let home=set.view; for (i,v) in ["cliff","orbit","below",home].enumerated() { DispatchQueue.main.asyncAfter(deadline:.now()+30+Double(i)*25) { self.go(v) } } }
    }
    /// opening Pelagia again (Spotlight, Finder) brings up its menu at the pointer, for when the menu bar is hidden or full
    func applicationShouldHandleReopen(_ a: NSApplication,hasVisibleWindows f: Bool)->Bool { if let m=item?.menu { DispatchQueue.main.async { NSApp.activate(ignoringOtherApps:true); m.popUp(positioning:nil,at:NSEvent.mouseLocation,in:nil) } }; return false }
    /// Open With › Pelagia, or an image dropped on the app's icon
    func application(_ a: NSApplication,open urls: [URL]) { guard let u=urls.first(where:{$0.isFileURL}) else {return}; DispatchQueue.main.async { self.usePicture(u) } }
    func quality()->Quality { switch set.quality { case "light": return .eco; case "balanced": return .balanced; case "full": return .ultra; default: return eco ? .eco:.balanced } }
    // ── windows ──
    func build() {
        loop.detach(); stages.forEach{$0.window.orderOut(nil)}; stages=NSScreen.screens.map{Stage($0,dev,model)}; stages.forEach{$0.hud.isHidden = !set.monitor}
        guard let s=stages.first else {return}; sync { r.idle { resize() } }; asp=Float(s.view.bounds.width/max(1,s.view.bounds.height)); seas=stages.map{$0.view.sea}; showPicture(false); loop.attach(s.view,fps:fps,paused:stopped); if world.state.pressure>0&&settled { stages.forEach{$0.view.fade(0,1.2)} }
    }
    func resize() { guard let v=stages.first?.view else {return}; let p=v.pixels; reel.build(dev,p.x,p.y); r.resize(p.x,p.y,panel:Int(min(SeaView.nativeWidth(stages[0].screen),CGFloat(p.x)))) }
    func setFPS(_ f: Int) { fps=f; odd=12; brisk=true; loop.rate(60) }
    /// the renderer thread and the menus take turns
    private var restedAt=0.0; private let gate=NSRecursiveLock(); func sync(_ f: ()->Void) { gate.lock(); f(); gate.unlock() }
    var asp: Float=1.6,seas=[CALayer](),reel=Reel(),settled=false; let pace=Pace()
    /// The sea runs on its own clock. It advances by exactly the time between two screen refreshes, so motion is even, and it never leaps to catch up after an interruption.
    private var clock=Date().timeIntervalSince1970,due=0.0,filling=true,lastHold=2,odd=0,brisk=false
    private func frame(_ show: Double) {
        if show>=due-0.004 {
            if filling,reel.waiting>=2||(!settled) { filling=false }
            if !filling,let c=reel.pop() { CATransaction.begin(); CATransaction.setDisableActions(true); for l in seas { l.contents=c.surface }; CATransaction.commit(); CATransaction.flush(); pace.shown(lastHold); lastHold=c.hold; due=(show-due>0.012 ? show:due)+Double(c.hold)/60 }
            else if settled { if !filling { dry+=1; filling=true }; pace.skip() }
            low=min(low,reel.waiting)
        }
        steer(show); for _ in 0..<2 { make() }
    }
    private var base: Int { max(1,60/fps) }
    /// render one frame ahead: the ocean moves on by exactly as long as the frame before it stays on screen
    private func make() {
        guard gate.lock(before:Date().addingTimeInterval(0.003)) else {return}; defer { gate.unlock() }; guard settled,r.ring.wait(timeout:.now()) == .success else {return}; guard let (n,c)=reel.blank() else { r.ring.signal(); return }
        let hold=max(base,Self.ladder[rung].1),step=Double(hold)/60; c.hold=hold; clock+=lastStep; lastStep=step; let real=Date().timeIntervalSince1970-clock; if abs(real-world.skew)>2 { world.skew=real }
        // the display link only needs to tick at full speed while frames of different lengths are in the reel
        odd=hold==base ? max(0,odd-1):12; if (odd>0) != brisk { brisk=odd>0; loop.rate(brisk ? 60:fps) }
        let want=Self.ladder[rung].0; if abs(want-r.dyn)>0.001 { r.setDyn(want<r.dyn ? max(want,r.dyn-0.03):min(want,r.dyn+0.004)) }; pace.gpu(r.gpuMs,r.dyn)
        autoreleasepool { let sdt=world.update(r,wall:clock,aspect:asp); r.draw(dt:sdt,now:clock,targets:[(c.texture,nil)]){[r,reel] in reel.done(n,c); r?.ring.signal()} }
    }
    /// What to give up, in order, when something else needs the GPU: first sharpness, then frame rate. Whatever the rate, frames stay evenly spaced.
    private static let ladder: [(Float,Int)]=[(1,2),(0.85,2),(0.70,2),(0.70,3),(0.55,3),(0.55,4),(0.45,4)]
    private var rung=0,easy=0,dry=0,low=9,lastStep=1/30.0,judged=0.0,calmSince=0.0,climbed=0.0,patience=6.0
    private func steer(_ now: Double) {
        guard settled else { judged=now+1.5; calmSince=now; dry=0; low=9; return }; guard now-judged>0.4 else {return}; judged=now
        // frames finishing in good time again, for three seconds running, means the rush is over: climb back quickly
        easy=r.gpuMs<Double(max(base,Self.ladder[rung].1))*1000/60*0.55 ? easy+1:0
        if dry>0||low==0 { easy=0; if now-climbed<12 { patience=min(90,patience*2) }; rung=min(Self.ladder.count-1,rung+(dry>0 ? 2:1)); calmSince=now; judged=now+0.4 }
        else if low<2 { calmSince=now } else if rung>0,now-calmSince>(easy>=8 ? 3:patience) { rung -= 1; climbed=now; calmSince=now } else if rung==0,now-climbed>120 { patience=6 }
        let d=rung>=3 ? 9:4; if d != reel.depth { reel.depth=d }; dry=0; low=9
    }
    // ── power governor: do nothing nobody can see ──
    func uncovered()->Double {
        guard let s=stages.first else {return 0}; let f=s.screen.frame,H=NSScreen.screens[0].frame.height; let W=24,V=16; var hit=[Bool](repeating:false,count:W*V); guard let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else {return 1}
        for w in list { guard (w[kCGWindowLayer as String] as? Int)==0,(w[kCGWindowAlpha as String] as? Double ?? 1)>0.9,let b=w[kCGWindowBounds as String] as? NSDictionary,let q=CGRect(dictionaryRepresentation:b) else {continue}; let y: Double=H-q.maxY; func cell(_ v: Double,_ o: Double,_ span: Double,_ n: Int)->Double { (v-o)/span*Double(n)-0.5 }; let x0=Int(ceil(cell(q.minX,f.minX,f.width,W))); let x1=Int(floor(cell(q.maxX,f.minX,f.width,W))); let y0=Int(ceil(cell(y,f.minY,f.height,V))); let y1=Int(floor(cell(y+q.height,f.minY,f.height,V))); if x0>x1||y0>y1||x1<0||y1<0||x0>=W||y0>=V {continue}; for j in max(0,y0)...max(0,min(V-1,y1)) { for i in max(0,x0)...max(0,min(W-1,x1)) { hit[j*W+i]=true } } }
        return 1-Double(hit.filter{$0}.count)/Double(W*V)
    }
    var onBattery: Bool { let s=IOPSCopyPowerSourcesInfo().takeRetainedValue(); return (IOPSGetProvidingPowerSourceType(s)?.takeUnretainedValue() as String?)==kIOPSBatteryPowerValue }
    func govern() {
        let occluded = !stages.contains{$0.window.occlusionState.contains(.visible)}; visible=uncovered(); let p=ProcessInfo.processInfo,bat=onBattery,low=p.isLowPowerModeEnabled,hot=p.thermalState.rawValue>=ProcessInfo.ThermalState.serious.rawValue
        let stop=paused||asleep||occluded||visible<0.02||(bat&&set.batteryRest); if stop != stopped { stopped=stop; loop.pause(stop); if stop { restedAt=Date().timeIntervalSince1970 } else if restedAt>0,Date().timeIntervalSince1970-restedAt>180 { stages.forEach{$0.view.veil.removeAllAnimations(); $0.view.veil.opacity=1; $0.view.fade(0,1.0)}; sync{ r.needsCloudReset=true } } }
        let slow=world.vantage.kind == .orbit; _=slow; var f=30; if low||hot { f=20 }; if set.quality=="full"&&(!bat)&&(!low) { f=60 }; if f != fps { setFPS(f) }
        let e=bat||low||hot; if e != eco { eco=e; if set.quality=="auto" { requality() } }
    }
    func requality() { sync { r.idle { r.quality=quality(); try? r.rebuild(); resize() } } }
    func second() {
        govern(); let now=Date().timeIntervalSince1970; if stopped||(!settled) {return}
        if now-lastReport>(world.timeScale>1 ? 1:30) { report() }
        if set.drift,now-lastDrift>set.d.double(forKey:"driftMinutes")*60 { lastDrift=now; drift() }
        if set.live { feed.fetch(world.spot){[weak self] in self?.sync{self?.world.ease()}} }
        if now-lastLog>4*3600,world.timeScale<=1,set.monitor { lastLog=now; Task { @MainActor in let rp=self.reading(); if let s=await Oracle.log(rp) { self.model.log=s; self.stages.forEach{$0.place()} } } }
    }
    func reading()->Report { var s: World.Snapshot!; sync { s=world.snapshot() }; return Report(s,t:s.sky) }
    func report() { lastReport=Date().timeIntervalSince1970; stages.forEach{$0.view.picture.light(world.sunY)}; guard set.monitor else {return}; model.r=reading(); model.live=set.live&&feed.has(world.spot)&&world.mood == .live&&world.custom==nil; let sun=world.sunY; model.bright=sun>0.15; DispatchQueue.main.async { self.stages.forEach{$0.place()} } }
    /// Drift: let the day choose the view. Low sun wants the long lens; rough weather wants the ship.
    func drift() { let s=world.state,y=Double(world.sunY); var c=["cliff","shore","open","line","drone","below","bridge","orbit","road"]; if y>0 && y<0.22 { c=["road","road","cliff","shore","open"] } else if s.wind>15 { c=["bridge","bridge","open","line","cliff"] } else if y < -0.1 { c=["road","orbit","cliff","shore"] } else if y>0.6 { c=["drone","below","shore","cliff","line"] }; c.removeAll{$0==world.vantage.id}; go(c.randomElement()!) }
    // ── changing scene ──
    func swap(_ d: Double=0.45,_ f: @escaping ()->Void) { stages.forEach{$0.view.fade(1,d)}; DispatchQueue.main.asyncAfter(deadline:.now()+d+0.03) { self.sync(f); self.settle() } }
    /// let the surf zone fill with real waves before anyone sees it
    func settle() { DispatchQueue.global(qos:.userInitiated).async { [self] in
        sync { settled=false; r.idle { let k=world.vantage.kind,coast=k == .coast||k == .aerial; let now=Date().timeIntervalSince1970; world.skew=0; let warm=coast ? 38.0:5.0,dt=1/30.0; if !coast { r.dropSurf() }; if k != .orbit { var t=now-warm; let limit=CACurrentMediaTime()+4; while t<now,CACurrentMediaTime()<limit { autoreleasepool { world.update(r,wall:t,aspect:asp); r.step(dt:dt,now:t,coast:coast) }; t+=dt } }; clock=max(now,clock); r.needsCloudReset=true; reel.flush() }; settled=true }
        DispatchQueue.main.async { self.stages.forEach{$0.view.fade(0,1.1)}; self.model.log=""; self.lastLog=0; DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { self.report() } } } }
    func go(_ id: String) { guard let v=Vantage.all.first(where:{$0.id==id}) else {return}; set.view=id; swap { self.world.vantage=v; self.lastDrift=Date().timeIntervalSince1970 } }
    func midnight(_ now: Double)->Double { let lon: Double=world.spot.lon*240; let d: Double=((now+lon)/86400).rounded(.down); return d*86400-lon }
    func applyTime() { let now=max(clock,Date().timeIntervalSince1970); let rs=Astro.riseSet(now,lat:world.spot.lat,lon:world.spot.lon); let mid=midnight(now)
        switch set.timeMode { case "sunrise": world.setClock(offsetTo:(rs.rise ?? mid+6*3600)+900,scale:0,wall:now); case "midday": world.setClock(offsetTo:mid+11.2*3600,scale:0,wall:now); case "golden": world.setClock(offsetTo:(rs.set ?? mid+18*3600)-1500,scale:0,wall:now); case "dusk": world.setClock(offsetTo:(rs.set ?? mid+18*3600)+540,scale:0,wall:now); case "night": world.setClock(offsetTo:mid+22.5*3600,scale:0,wall:now); case "day": world.setClock(offsetTo:now,scale:144,wall:now); case "week": world.setClock(offsetTo:now,scale:1008,wall:now); default: world.setClock(offsetTo:nil,scale:1,wall:now) } }
    // ── menu ──
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems(); func add(_ m: NSMenu,_ t: String,_ s: Selector?,_ icon: String?=nil,_ on: Bool=false,_ o: Any?=nil,_ sub: String?=nil)->NSMenuItem { let i=NSMenuItem(title:t,action:s,keyEquivalent:""); i.target=self; i.representedObject=o; i.state=on ? .on:.off; if let n=icon { i.image=NSImage(systemSymbolName:n,accessibilityDescription:nil) }; if let sub,#available(macOS 14.4,*) { i.subtitle=sub }; i.isEnabled=s != nil; m.addItem(i); return i }
        func menu(_ t: String,_ icon: String,_ f: (NSMenu)->Void) { let i=add(m,t,#selector(noop),icon); let s=NSMenu(); s.autoenablesItems=false; f(s); i.submenu=s }
        let rp=reading(); _=add(m,"\(rp.place)  \(String(format:"%.1f",rp.hs)) m at \(Int(rp.tp.rounded())) s",nil,nil,false,nil,rp.phrase); m.addItem(.separator())
        _=add(m,"Change Picture…",#selector(choosePicture),"photo.on.rectangle"); menu("Picture","photo") { s in
            let rec=Pictures.recent; for u in rec.prefix(12) { let i=add(s,u.deletingPathExtension().lastPathComponent,#selector(pickPicture),nil,set.showPicture&&u.lastPathComponent==set.picture,u); if let c=Pictures.load(u,64) { i.image=NSImage(cgImage:c,size:NSSize(width:Double(c.width)/2,height:Double(c.height)/2)) } }; if !rec.isEmpty { s.addItem(.separator()) }
            let p=add(s,"Paste Picture",#selector(pastePicture),"doc.on.clipboard"); p.isEnabled=NSImage.canInit(with:NSPasteboard.general); let h=add(s,"Show Picture",#selector(togglePicture),"eye",set.showPicture); h.isEnabled = !set.picture.isEmpty; s.addItem(.separator()); for (n,k) in [("Small",0.55),("Medium",0.78),("Large",1.0)] { _=add(s,n,#selector(sizePicture),nil,abs(set.pictureSize-k)<0.01,k) } }
        m.addItem(.separator()); menu("View","binoculars") { s in for v in Vantage.all { _=add(s,v.name,#selector(pickView),v.icon,world.vantage.id==v.id,v.id,v.blurb) }; s.addItem(.separator()); _=add(s,"Drift Between Views",#selector(toggleDrift),"arrow.triangle.swap",set.drift,nil,"Follows the light and the weather") }
        menu("Weather","cloud.sun") { s in for x in Mood.allCases { _=add(s,x.rawValue,#selector(pickMood),x.icon,world.custom==nil&&world.mood==x,x.rawValue); if x == .live { s.addItem(.separator()) } } }
        menu("Break","mappin.and.ellipse") { s in for x in Spot.all { _=add(s,x.name,#selector(pickSpot),nil,x.name==world.spot.name,x.name,x.region) } }
        menu("Time","clock") { s in for (k,n,i) in [("now","Now","clock"),("","",""),("sunrise","Hold at Sunrise","sunrise"),("midday","Hold at Midday","sun.max"),("golden","Hold at Golden Hour","sun.horizon"),("dusk","Hold at Dusk","sunset"),("night","Hold at Night","moon.stars"),("","",""),("day","A Day in 10 Minutes","forward"),("week","A Week in 10 Minutes","forward.end")] { if k.isEmpty { s.addItem(.separator()) } else { _=add(s,n,#selector(pickTime),i,set.timeMode==k,k) } } }
        m.addItem(.separator()); _=add(m,"Describe a Sea…",#selector(describe),"text.bubble",world.custom != nil); if case .off(let why)=Oracle.status { _=add(m,why,#selector(openAI),nil) }
        _=add(m,"Follow the Real Forecast",#selector(toggleLive),"dot.radiowaves.left.and.right",set.live); _=add(m,"Show Surf Monitor",#selector(toggleHUD),"gauge.with.dots.needle.33percent",set.monitor); m.addItem(.separator())
        menu("Quality","slider.horizontal.3") { s in for (k,n,b) in [("auto","Automatic","Panel-sharp, eases off when the Mac is busy"),("light","Light","Lowest power"),("balanced","Balanced","30 frames a second"),("full","Full Detail","Sharpest, 60 frames a second, most power")] { _=add(s,n,#selector(pickQuality),nil,set.quality==k,k,b) }; s.addItem(.separator()); _=add(s,"Rest on Battery",#selector(toggleRest),nil,set.batteryRest) }
        _=add(m,"Save a Still to Pictures",#selector(still),"camera"); _=add(m,paused ? "Resume":"Pause",#selector(togglePause),paused ? "play":"pause"); _=add(m,"Open at Login",#selector(toggleLogin),nil,SMAppService.mainApp.status == .enabled); m.addItem(.separator()); let q=NSMenuItem(title:"Quit Pelagia",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q"); m.addItem(q)
    }
    @objc func noop() {}
    // ── the picture ──
    func showPicture(_ anim: Bool) { let u=set.showPicture&&(!set.picture.isEmpty) ? Pictures.dir.appendingPathComponent(set.picture):nil; stages.forEach{$0.picture(u,set.pictureSize,anim); $0.view.picture.light(world.sunY)} }
    func usePicture(_ u: URL) { if let a=Pictures.adopt(u) { set.picture=a.lastPathComponent; set.showPicture=true; showPicture(true) } else { let a=NSAlert(); a.messageText="That file isn’t a picture Pelagia can read"; a.informativeText="Try a JPEG, PNG or HEIC."; NSApp.activate(ignoringOtherApps:true); a.runModal() } }
    @objc func choosePicture() { let p=NSOpenPanel(); p.allowedContentTypes=[.image]; p.allowsMultipleSelection=false; p.prompt="Use Picture"; NSApp.activate(ignoringOtherApps:true); if p.runModal() == .OK,let u=p.url { usePicture(u) } }
    @objc func pickPicture(_ i: NSMenuItem) { usePicture(i.representedObject as! URL) }
    @objc func pastePicture() { let pb=NSPasteboard.general; if let u=(pb.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL])?.first { usePicture(u) } else if let i=NSImage(pasteboard:pb),let u=Pictures.adopt(i) { usePicture(u) } }
    @objc func togglePicture() { set.showPicture.toggle(); showPicture(true) }
    @objc func sizePicture(_ i: NSMenuItem) { set.pictureSize=i.representedObject as! Double; showPicture(false) }
    @objc func openAI() { if let u=URL(string:"x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(u) } }
    @objc func pickView(_ i: NSMenuItem) { set.drift=false; go(i.representedObject as! String) }
    @objc func toggleDrift() { set.drift.toggle(); lastDrift=Date().timeIntervalSince1970; if set.drift { drift() } }
    @objc func pickMood(_ i: NSMenuItem) { let x=Mood(rawValue:i.representedObject as! String)!; set.mood=x; sync { world.custom=nil; world.mood=x }; lastReport=Date().timeIntervalSince1970-24; lastLog=0; model.log="" }
    @objc func pickSpot(_ i: NSMenuItem) { let s=Spot.all.first{$0.name==i.representedObject as! String}!; set.spot=s; swap { self.world.spot=s; self.applyTime(); if self.set.live { self.feed.fetch(s){self.sync{self.world.ease()}} } } }
    @objc func pickTime(_ i: NSMenuItem) { set.timeMode=i.representedObject as! String; swap { self.applyTime() } }
    @objc func pickQuality(_ i: NSMenuItem) { set.quality=i.representedObject as! String; requality(); govern() }
    @objc func toggleRest() { set.batteryRest.toggle(); govern() }
    @objc func toggleLive() { set.live.toggle(); if set.live { sync { world.custom=nil; if world.mood != .live { world.mood = .live; set.mood = .live } }; feed.fetch(world.spot){[weak self] in guard let s=self else {return}; s.sync{s.world.ease()}; s.report(); if !s.feed.has(s.world.spot) { let a=NSAlert(); a.messageText="Couldn’t reach the forecast"; a.informativeText="Pelagia will keep trying and use its own weather until it connects."; NSApp.activate(ignoringOtherApps:true); a.runModal() } } } else { sync{world.ease()} }; lastReport=0 }
    @objc func toggleHUD() { set.monitor.toggle(); stages.forEach{$0.hud.isHidden = !set.monitor}; report() }
    @objc func togglePause() { paused.toggle(); govern() }
    @objc func toggleLogin() { do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } } catch { let a=NSAlert(); a.messageText="Couldn’t change the login item"; a.informativeText="Move Pelagia to your Applications folder, then try again."; NSApp.activate(ignoringOtherApps:true); a.runModal() } }
    @objc func still() {
        guard let s=stages.first else {return}; _=s; let W=reel.size.x,H=reel.size.y; let td=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:W,height:H,mipmapped:false); td.usage=[.renderTarget,.shaderRead]; td.storageMode = .shared; guard let out=dev.makeTexture(descriptor:td) else {return}
        sync { let dt=world.update(r,wall:clock+1/60.0,aspect:asp); clock+=1/60.0; r.draw(dt:dt,now:clock,targets:[(out,nil)],wait:true) }; let f=DateFormatter(); f.dateFormat="yyyy-MM-dd HH.mm.ss"; let p=FileManager.default.urls(for:.picturesDirectory,in:.userDomainMask)[0].appendingPathComponent("Pelagia \(world.spot.name) \(f.string(from:Date())).png"); Shot.save(out,p.path); NSWorkspace.shared.activateFileViewerSelecting([p])
    }
    @objc func describe() {
        if wish==nil { let p=NSPanel(contentRect:NSRect(x:0,y:0,width:460,height:116),styleMask:[.titled,.closable,.fullSizeContentView,.nonactivatingPanel],backing:.buffered,defer:false); p.title="Describe a Sea"; p.isFloatingPanel=true; p.level = .floating; p.isReleasedWhenClosed=false
            let f=NSTextField(frame:NSRect(x:20,y:46,width:420,height:28)); f.placeholderString="A cold dawn after the storm, long lines rolling in"; f.font = .systemFont(ofSize:14); f.bezelStyle = .roundedBezel; f.target=self; f.action=#selector(conjure); let b=NSButton(title:"Make It",target:self,action:#selector(conjure)); b.frame=NSRect(x:350,y:10,width:92,height:28); b.keyEquivalent="\r"; let c=NSButton(title:"Back to Living Weather",target:self,action:#selector(unconjure)); c.frame=NSRect(x:16,y:10,width:190,height:28); p.contentView!.addSubview(f); p.contentView!.addSubview(b); p.contentView!.addSubview(c); wish=p; wishField=f; p.center() }
        NSApp.activate(ignoringOtherApps:true); wish!.makeKeyAndOrderFront(nil); wish!.makeFirstResponder(wishField)
    }
    @objc func unconjure() { wish?.orderOut(nil); sync { world.custom=nil; world.mood = .live }; set.mood = .live; set.timeMode="now"; swap { self.applyTime() } }
    @objc func conjure() { guard let t=wishField?.stringValue,!t.isEmpty else {return}; wish?.orderOut(nil); let base=world.climate.at(world.skyTime(Date().timeIntervalSince1970)),f=world.spot.facing
        Task { @MainActor in let w=await Oracle.imagine(t,base:base,facing:f); self.swap { self.world.custom=w.sea; if let h=w.hour { let now=max(self.clock,Date().timeIntervalSince1970); let mid=self.midnight(now); self.world.setClock(offsetTo:mid+h*3600,scale:0,wall:now) }; if let v=w.view,let vv=Vantage.all.first(where:{$0.id==v}) { self.set.view=v; self.world.vantage=vv } } } }
}

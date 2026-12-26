import Foundation
import Metal
import QuartzCore

/// Reads the SoC's own energy counters (the ones powermetrics uses) without root. Bench only: the wallpaper never loads this.
final class PowerMeter {
    typealias CopyF=@convention(c)(CFString?,CFString?,UInt64,UInt64,UInt64)->Unmanaged<CFMutableDictionary>?
    typealias SubF=@convention(c)(UnsafeMutableRawPointer?,CFMutableDictionary,UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>,UInt64,CFTypeRef?)->OpaquePointer?
    typealias SamF=@convention(c)(OpaquePointer,CFMutableDictionary?,CFTypeRef?)->Unmanaged<CFDictionary>?
    typealias DelF=@convention(c)(CFDictionary,CFDictionary,CFTypeRef?)->Unmanaged<CFDictionary>?
    typealias StrF=@convention(c)(CFDictionary)->Unmanaged<CFString>?
    typealias IntF=@convention(c)(CFDictionary,Int32)->Int64
    let samF: SamF,delF: DelF,nameF: StrF,unitF: StrF,intF: IntF; let sub: OpaquePointer; var chans: Unmanaged<CFMutableDictionary>?; var last: CFDictionary,lastT: Double
    init?() {
        guard let h=dlopen("/usr/lib/libIOReport.dylib",RTLD_NOW) else {return nil}; func s<T>(_ n: String,_ t: T.Type)->T? { dlsym(h,n).map{unsafeBitCast($0,to:t)} }
        guard let cp=s("IOReportCopyChannelsInGroup",CopyF.self),let sb=s("IOReportCreateSubscription",SubF.self),let sa=s("IOReportCreateSamples",SamF.self),let de=s("IOReportCreateSamplesDelta",DelF.self),let nm=s("IOReportChannelGetChannelName",StrF.self),let un=s("IOReportChannelGetUnitLabel",StrF.self),let it=s("IOReportSimpleGetIntegerValue",IntF.self) else {return nil}
        samF=sa;delF=de;nameF=nm;unitF=un;intF=it; guard let c=cp("Energy Model" as CFString,nil,0,0,0)?.takeRetainedValue() else {return nil}; var out: Unmanaged<CFMutableDictionary>?; guard let q=sb(nil,c,&out,0,nil) else {return nil}; sub=q;chans=out; guard let f=sa(q,out?.takeUnretainedValue(),nil)?.takeRetainedValue() else {return nil}; last=f;lastT=CFAbsoluteTimeGetCurrent()
    }
    /// average watts per rail since the previous call
    func read()->[String:Double] {
        guard let n=samF(sub,chans?.takeUnretainedValue(),nil)?.takeRetainedValue() else {return [:]}; let t=CFAbsoluteTimeGetCurrent(),dt=t-lastT; guard let d=delF(last,n,nil)?.takeRetainedValue() as? [String:Any],let a=d["IOReportChannels"] as? [CFDictionary] else {return [:]}; last=n;lastT=t; var o=[String:Double]()
        for c in a { guard let nm=nameF(c)?.takeUnretainedValue() as String? else {continue}; let u=(unitF(c)?.takeUnretainedValue() as String? ?? "").trimmingCharacters(in:.whitespaces); let k=u=="mJ" ? 1e-3:u=="uJ" ? 1e-6:u=="nJ" ? 1e-9:0; let w=Double(intF(c,0))*k/dt; if nm=="GPU Energy"||nm=="CPU Energy"||nm.hasPrefix("ANE")||nm.hasPrefix("DRAM") { o[nm,default:0]+=w } }
        return o
    }
}
enum Bench {
    static func run() {
        guard let m=PowerMeter() else { print("no power counters"); return }; let secs=Double(Shot.arg("secs") ?? "6")!,fps=Double(Shot.arg("fps") ?? "30")!; let W=Int(Shot.arg("w") ?? "2560")!,H=Int(Shot.arg("h") ?? "1664")!; let dev=MTLCreateSystemDefaultDevice()!
        var ql=Quality.balanced; if let q=Shot.arg("quality") { ql=q=="ultra" ? .ultra:q=="eco" ? .eco:.balanced }; if let s=Shot.arg("scale") { ql.scale=Float(s)! }; if let s=Shot.arg("msaa") { ql.msaa=Int(s)! }; let r=try! Renderer(dev,quality:ql); r.resize(W,H,panel:Shot.arg("panel").flatMap{Int($0)})
        let td=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:W,height:H,mipmapped:false); td.usage=[.renderTarget,.shaderRead]; td.storageMode = .private; let out=dev.makeTexture(descriptor:td)!
        func f(_ o: [String:Double])->String { ["GPU Energy","CPU Energy","ANE","DRAM"].map{k in let v=o.filter{$0.key.hasPrefix(k)}.values.reduce(0,+); return "\(k.prefix(4)) \(String(format:"%.0f",v*1000))mW"}.joined(separator:"  ") }
        for spec in CommandLine.arguments.filter({$0.contains("|")}) { let p=spec.split(separator:"|").map(String.init); let w=World(Spot.home); w.mood=Mood.allCases.first{"\($0)"==p[1]} ?? .live; w.vantage=Vantage.all.first{$0.id==p[0]}!; let hm=p[2].split(separator:":").map{Double($0)!}; let wall0=Date().timeIntervalSince1970; w.setClock(offsetTo:floor(wall0/86400)*86400+(hm[0]+hm[1]/60-w.spot.lon/15)*3600,scale:1,wall:wall0); r.dropSurf()
            Thread.sleep(forTimeInterval:1); _=m.read(); Thread.sleep(forTimeInterval:3); let idle=m.read(); var ms=[Double]()
            func loop(_ s: Double) { let end=CACurrentMediaTime()+s; var next=CACurrentMediaTime(); while next<end { autoreleasepool { let t=Date().timeIntervalSince1970; w.update(r,wall:t,aspect:Float(W)/Float(H)); r.ring.wait(); r.draw(dt:1/fps,now:t,targets:[(out,nil)]){r.ring.signal()} }; ms.append(r.gpuMs); next+=1/fps; let z=next-CACurrentMediaTime(); if z>0 { Thread.sleep(forTimeInterval:z) } } }
            if CommandLine.arguments.contains("--profile") { loop(1); r.profiling=true; r.prof=[:]; loop(secs); r.profiling=false; print(p[0],p[1],r.prof.map{k,v in "\(k) \(String(format:"%.2f",v.sorted()[v.count/2]))"}.sorted().joined(separator:"  ")); continue }; loop(2); ms=[]; _=m.read(); loop(secs); let on=m.read(); ms.sort(); func v(_ k: String)->Double { (on.filter{$0.key.hasPrefix(k)}.values.reduce(0,+)-idle.filter{$0.key.hasPrefix(k)}.values.reduce(0,+))*1000 }
            print("\(p[0])|\(p[1]) gpu median \(String(format:"%.1f",ms[ms.count/2]))ms  idle[\(f(idle))]  running[\(f(on))]  added: GPU \(Int(v("GPU"))) CPU \(Int(v("CPU"))) DRAM \(Int(v("DRAM"))) mW") }
    }
}

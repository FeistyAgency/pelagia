import Foundation
import Metal
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Offline stills: the same code path as the wallpaper, rendered to PNG. Used for tuning and regression checks.
enum Shot {
    static func arg(_ n: String,_ a: [String]=CommandLine.arguments)->String? { guard let i=a.firstIndex(of:"--"+n),i+1<a.count else {return nil}; return a[i+1] }
    static func save(_ t: MTLTexture,_ path: String) {
        let w=t.width,h=t.height; var b=[UInt8](repeating:0,count:w*h*4); t.getBytes(&b,bytesPerRow:w*4,from:MTLRegionMake2D(0,0,w,h),mipmapLevel:0)
        let cs=CGColorSpace(name:CGColorSpace.displayP3)!; let c=CGContext(data:&b,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:cs,bitmapInfo:CGImageAlphaInfo.noneSkipFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)!
        let d=CGImageDestinationCreateWithURL(URL(fileURLWithPath:path) as CFURL,(path.hasSuffix("jpg") ? UTType.jpeg:UTType.png).identifier as CFString,1,nil)!; CGImageDestinationAddImage(d,c.makeImage()!,[kCGImageDestinationLossyCompressionQuality:0.92] as CFDictionary); CGImageDestinationFinalize(d)
    }
    /// each spec: view|mood|local solar time "HH:MM" or date|output[|spot[|warm seconds]]
    static func run() {
        let W=Int(arg("w") ?? "1280")!,H=Int(arg("h") ?? "832")!; let dev=MTLCreateSystemDefaultDevice()!
        var ql=Quality.balanced; if let m=arg("quality") { ql=m=="ultra" ? .ultra:m=="eco" ? .eco:.balanced }; if let s=arg("scale") { ql.scale=Float(s)! }
        let t0=Date(); let r: Renderer; do { r=try Renderer(dev,quality:ql) } catch { print("SHADER ERROR\n\(error)"); exit(2) }; print(String(format:"init %.2fs",Date().timeIntervalSince(t0)))
        let td=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:W,height:H,mipmapped:false); td.usage=[.renderTarget,.shaderRead]; td.storageMode = .shared; let out=dev.makeTexture(descriptor:td)!; r.resize(W,H)
        for spec in CommandLine.arguments.filter({$0.contains("|")}) {
            let p=spec.split(separator:"|",omittingEmptySubsequences:false).map(String.init); let w=World(p.count>4&&p[4] != "" ? Spot.all.first{$0.name.lowercased().hasPrefix(p[4].lowercased())}!:Spot.home); w.mood=Mood.allCases.first{"\($0)"==p[1]} ?? .live; w.vantage=Vantage.all.first{$0.id==p[0]}!
            var wall=1798176000.0+(Double(arg("day") ?? "0")!)*86400; let hm=p[2].split(separator:":").map{Double($0)!}; let sky=floor(wall/86400)*86400+(hm[0]+hm[1]/60-w.spot.lon/15)*3600; w.setClock(offsetTo:sky,scale:1,wall:wall)
            let warm=p.count>5 ? Double(p[5])!:(w.vantage.kind == .coast||w.vantage.kind == .aerial ? 75:12); let coast=w.vantage.kind == .coast||w.vantage.kind == .aerial; r.dropSurf(); let dt=1/30.0
            for _ in 0..<Int(warm/dt) { wall+=dt; w.update(r,wall:wall,aspect:Float(W)/Float(H)); r.step(dt:dt,now:wall,coast:coast) }
            var ms=[Double](); r.needsCloudReset=true; for _ in 0..<14 { wall+=dt; w.update(r,wall:wall,aspect:Float(W)/Float(H)); r.draw(dt:dt,now:wall,targets:[(out,nil)],wait:true); ms.append(r.gpuMs) }
            save(out,p[3]); let v=r.stats(); let S=w.state; let msv=ms.suffix(8).map{String(format:"%.1f",$0)}.joined(separator:" ")
            print("\(p[0]) \(p[1]) \(p[2]) gpu ms[\(msv)]",String(format:"Hs want %.2f got %.2f (casc %.2f %.2f %.2f %.3f) wind %.1f cloud %.2f rain %.2f tide %.2f sunY %.2f thr %.2f %.2f %.2f resid %.4f",S.hs,4*sqrt(v.reduce(0,+)),4*sqrt(v[0]),4*sqrt(v[1]),4*sqrt(v[2]),4*sqrt(v[3]),S.wind,S.cloud,S.rain,w.tide,r.u.sun.y,r.u.foamThr.x,r.u.foamThr.y,r.u.foamThr.z,r.u.sea.w))
        }
    }
}

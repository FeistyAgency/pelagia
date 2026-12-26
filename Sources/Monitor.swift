import SwiftUI

final class MonitorModel: ObservableObject { @Published var r: Report?; @Published var log=""; @Published var live=false; @Published var bright=false }

/// The surf monitor: quiet type floating on the water. Redraws once a minute.
struct MonitorView: View {
    @ObservedObject var m: MonitorModel
    func num(_ v: String,_ u: String,_ l: String)->some View { VStack(alignment:.leading,spacing:1) { HStack(alignment:.firstTextBaseline,spacing:3) { Text(v).font(.system(size:27,weight:.light,design:.rounded)).monospacedDigit(); Text(u).font(.system(size:11,weight:.medium,design:.rounded)).opacity(0.7) }; Text(l).font(.system(size:10.5,weight:.medium,design:.rounded)).opacity(0.72) } }
    var body: some View {
        if let r=m.r {
            VStack(alignment:.leading,spacing:13) {
                HStack(alignment:.firstTextBaseline,spacing:8) { Text(r.place).font(.system(size:21,weight:.semibold,design:.rounded)); Text(r.region).font(.system(size:13,weight:.regular,design:.rounded)).opacity(0.72); Spacer(minLength:8); if m.live { Label("Buoy",systemImage:"dot.radiowaves.left.and.right").font(.system(size:10.5,weight:.semibold,design:.rounded)).opacity(0.85) }; Text(r.rating.capitalized).font(.system(size:11.5,weight:.semibold,design:.rounded)).padding(.horizontal,8).padding(.vertical,2.5).background(Capsule().fill(.white.opacity(0.18))) }
                Text(m.log.isEmpty ? r.phrase:m.log).font(.system(size:13,weight:.regular,design:.rounded)).lineSpacing(2).fixedSize(horizontal:false,vertical:true).opacity(0.94)
                HStack(alignment:.top,spacing:22) {
                    num(String(format:"%.1f",r.hs),"m",String(format:"%.0f s from %@",r.tp,Report.compass(r.dir)))
                    num(String(format:"%.0f",r.wind*1.944),"kn","\(Report.compass(r.windDir)) \(r.shore)")
                    num(String(format:"%.0f",r.pressure),"hPa",r.trend>0.9 ? "Rising":r.trend < -0.9 ? "Falling":"Steady")
                    num(String(format:"%.0f",r.sst),"°C","Water")
                }
                TideCurve(r:r).frame(height:58)
                HStack(spacing:14) { Label(r.clock(r.rise),systemImage:"sunrise"); Label(r.clock(r.set),systemImage:"sunset"); HStack(spacing:5) { MoonGlyph(f:r.moon,wax:r.waxing).frame(width:12,height:12); Text(String(format:"%.0f%%",r.moon*100)) }; Spacer(); Text("\(r.turnHigh ? "High":"Low") tide \(r.clock(r.turnAt))") }.font(.system(size:11.5,weight:.medium,design:.rounded)).monospacedDigit().opacity(0.86)
            }.foregroundStyle(.white).frame(width:372).padding(20).background(RoundedRectangle(cornerRadius:22,style:.continuous).fill(LinearGradient(colors:[.black.opacity(m.bright ? 0.34:0.20),.black.opacity(m.bright ? 0.26:0.13)],startPoint:.top,endPoint:.bottom))).shadow(color:.black.opacity(0.28),radius:3,y:1)
        }
    }
}
struct TideCurve: View {
    let r: Report
    var body: some View { Canvas { (c: inout GraphicsContext,s: CGSize) in draw(&c,s) } }
    private func draw(_ c: inout GraphicsContext,_ s: CGSize) {
        let lo: Double=r.curve.min()!-0.05, hi: Double=r.curve.max()!+0.05, span: Double=max(0.2,hi-lo), n: Double=Double(r.curve.count-1)
        func yy(_ v: Double)->Double { let f: Double=1-(v-lo)/span; return 4+(s.height-8)*f }
        var p=Path(); for i in 0..<r.curve.count { let x: Double=s.width*Double(i)/n; p.addPoint(CGPoint(x:x,y:yy(r.curve[i])),i==0) }
        var f=p; f.addLine(to:CGPoint(x:s.width,y:s.height)); f.addLine(to:CGPoint(x:0,y:s.height)); f.closeSubpath()
        let g=Gradient(colors:[Color.white.opacity(0.26),Color.white.opacity(0.02)]); c.fill(f,with:.linearGradient(g,startPoint:.zero,endPoint:CGPoint(x:0,y:s.height)))
        let nx: Double=s.width*r.now; var past=c; past.clip(to:Path(CGRect(x:0,y:0,width:nx,height:s.height))); past.stroke(p,with:.color(.white.opacity(0.45)),lineWidth:1.5)
        var fut=c; fut.clip(to:Path(CGRect(x:nx,y:0,width:s.width-nx,height:s.height))); fut.stroke(p,with:.color(.white.opacity(0.95)),lineWidth:1.5)
        let y=yy(r.tide); c.fill(Path(ellipseIn:CGRect(x:nx-4,y:y-4,width:8,height:8)),with:.color(.white))
        let label: String=String(format:"%+.1f m",r.tide); let t=c.resolve(Text(label).font(.system(size:10.5,weight:.semibold,design:.rounded)).foregroundColor(.white)); let ty: Double=y<16 ? y+12:y-9; c.draw(t,at:CGPoint(x:nx+9,y:ty),anchor:.leading)
    }
}
struct MoonGlyph: View { let f: Double,wax: Bool
    var body: some View { Canvas { (c: inout GraphicsContext,s: CGSize) in draw(&c,s) } }
    private func draw(_ c: inout GraphicsContext,_ s: CGSize) {
        let R: Double=s.width/2, sg: Double=wax ? 1 : -1, k: Double=1-2*f; c.fill(Path(ellipseIn:CGRect(origin:.zero,size:s)),with:.color(.white.opacity(0.22))); var p=Path()
        for i in 0...24 { let a: Double = -Double.pi/2+Double(i)/24*Double.pi; p.addPoint(CGPoint(x:R+sg*R*cos(a),y:R+R*sin(a)),i==0) }
        for i in 0...24 { let a: Double=Double.pi/2-Double(i)/24*Double.pi; p.addPoint(CGPoint(x:R+sg*R*k*cos(a),y:R+R*sin(a)),false) }
        p.closeSubpath(); c.fill(p,with:.color(.white))
    }
}
extension Path { mutating func addPoint(_ p: CGPoint,_ first: Bool) { if first { move(to:p) } else { addLine(to:p) } } }

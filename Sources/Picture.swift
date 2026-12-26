import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The picture that floats over the sea. Pictures are copied into Application Support, so moving the original never breaks the desktop.
enum Pictures {
    static let dir: URL = { let u=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Pelagia/Pictures"); try? FileManager.default.createDirectory(at:u,withIntermediateDirectories:true); return u }()
    static var recent: [URL] { let k: Set<URLResourceKey>=[.contentModificationDateKey]; return ((try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:Array(k),options:.skipsHiddenFiles)) ?? []).sorted{((try? $0.resourceValues(forKeys:k).contentModificationDate) ?? .distantPast)>((try? $1.resourceValues(forKeys:k).contentModificationDate) ?? .distantPast)} }
    static func load(_ u: URL,_ px: Int)->CGImage? { guard let s=CGImageSourceCreateWithURL(u as CFURL,nil) else {return nil}; return CGImageSourceCreateThumbnailAtIndex(s,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:px] as CFDictionary) }
    static func adopt(_ u: URL)->URL? {
        if u.deletingLastPathComponent().standardizedFileURL==dir.standardizedFileURL { return u }; guard load(u,64) != nil else {return nil}
        var name=u.lastPathComponent; if name.count>40 { name="Picture \(stamp()).\(u.pathExtension)" }; var t=dir.appendingPathComponent(name); if FileManager.default.fileExists(atPath:t.path) { if FileManager.default.contentsEqual(atPath:t.path,andPath:u.path) { return t }; t=dir.appendingPathComponent("\(t.deletingPathExtension().lastPathComponent) \(stamp()).\(u.pathExtension)") }
        do { try FileManager.default.copyItem(at:u,to:t); try? FileManager.default.setAttributes([.modificationDate:Date()],ofItemAtPath:t.path); return t } catch { return nil }
    }
    static func adopt(_ i: NSImage)->URL? { guard let d=i.tiffRepresentation,let b=NSBitmapImageRep(data:d),let p=b.representation(using:.png,properties:[:]) else {return nil}; let t=dir.appendingPathComponent("Pasted \(stamp()).png"); do { try p.write(to:t); return t } catch { return nil } }
    static func stamp()->String { let f=DateFormatter(); f.dateFormat="yyyy-MM-dd HH.mm.ss"; return f.string(from:Date()) }
}
/// A print with a soft shadow, lit by the same sky as the water. Pure Core Animation: once placed it costs nothing to keep on screen.
final class PictureLayer: CALayer {
    let art=CALayer(),shade=CALayer(); private var url: URL?
    override init() { super.init(); art.masksToBounds=true; art.contentsGravity = .resizeAspectFill; art.cornerCurve = .continuous; shade.backgroundColor=NSColor(red:0.01,green:0.03,blue:0.07,alpha:1).cgColor; shade.opacity=0; art.addSublayer(shade); addSublayer(art); shadowColor=NSColor.black.cgColor; shadowOpacity=0.42; shadowRadius=34; shadowOffset=CGSize(width:0,height:-16) }
    override init(layer: Any) { super.init(layer:layer) }
    required init?(coder: NSCoder) { fatalError() }
    /// centred in the space between menu bar and Dock, never closer than the margin on any side
    func show(_ u: URL?,in area: CGRect,size k: Double,scale: CGFloat,animated: Bool) {
        guard let u,let im=Pictures.load(u,Int(max(area.width,area.height)*scale)) else { url=nil; isHidden=true; return }
        let margin: CGFloat=max(48,min(area.width,area.height)*0.09); let bw: CGFloat=(area.width-2*margin)*CGFloat(k); let bh: CGFloat=(area.height-2*margin)*CGFloat(k); let box=CGSize(width:bw,height:bh); let ar: CGFloat=CGFloat(im.width)/CGFloat(im.height); var s=CGSize(width:box.height*ar,height:box.height); if s.width>box.width { s=CGSize(width:box.width,height:box.width/ar) }
        CATransaction.begin(); CATransaction.setDisableActions(true); isHidden=false; let r=CGRect(x:(area.midX-s.width/2).rounded(),y:(area.midY-s.height/2).rounded(),width:s.width.rounded(),height:s.height.rounded()); frame=r; art.frame=bounds; shade.frame=bounds; art.contentsScale=scale; let rad=min(r.width,r.height)*0.018; art.cornerRadius=rad; shadowPath=CGPath(roundedRect:bounds,cornerWidth:rad,cornerHeight:rad,transform:nil); art.contents=im; CATransaction.commit()
        if animated,url != u { let t=CATransition(); t.type = .fade; t.duration=0.6; art.add(t,forKey:"swap") }; url=u
    }
    /// dims at night so a white page never glares over a dark sea
    func light(_ sun: Float) { let day: Double=smooth(-0.16,0.16,Double(sun)); let o: Float=Float(0.50-0.46*day); if abs(o-shade.opacity)>0.01 { let a=CABasicAnimation(keyPath:"opacity"); a.fromValue=shade.opacity; a.toValue=o; a.duration=2; shade.opacity=o; shade.add(a,forKey:"o") } }
}
/// Lets an image be dropped straight onto the menu bar icon.
final class DropView: NSView {
    var onDrop: ((URL)->Void)?
    override init(frame f: NSRect) { super.init(frame:f); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint)->NSView? { nil }
    private func url(_ s: NSDraggingInfo)->URL? { (s.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingContentsConformToTypes:[UTType.image.identifier]]) as? [URL])?.first }
    override func draggingEntered(_ s: NSDraggingInfo)->NSDragOperation { url(s)==nil ? []:.copy }
    override func performDragOperation(_ s: NSDraggingInfo)->Bool { guard let u=url(s) else {return false}; onDrop?(u); return true }
}

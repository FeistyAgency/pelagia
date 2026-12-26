import AppKit
import Metal
import IOSurface

/// A short reel of finished frames. The renderer works ahead and the display takes one per tick, so a busy GPU can stall for a fifth of a second unseen.
/// Every frame carries how many sixtieths of a second it stays up, and the next one is exactly that much later in ocean time. If the reel ever runs dry the sea holds still for a moment and carries on; it can't jump.
final class Reel {
    final class Cell { var hold=2; let surface: IOSurface,texture: MTLTexture; init(_ s: IOSurface,_ t: MTLTexture) { surface=s; texture=t } }
    /// how many frames to keep waiting: a longer reel rides out longer stalls, and is only paid for while the GPU is crowded
    var depth=4 { didSet { if depth<oldValue { lock.lock(); while made>depth+3,!free.isEmpty { free.removeFirst(); made -= 1 }; lock.unlock() } } }
    private var made=0,dev: MTLDevice!,space: CFTypeRef?; private var free=[Cell](),ready=[(Int,Cell)](),shown=[Cell](),next=0,take=0; private let lock=NSLock(); private(set) var size=SIMD2<Int>(0,0)
    func build(_ d: MTLDevice,_ w: Int,_ h: Int) {
        lock.lock(); defer {lock.unlock()}; if size==SIMD2(w,h) {return}; size=SIMD2(w,h); ready=[]; shown=[]; next=0; take=0
        dev=d; space=CGColorSpace(name:CGColorSpace.displayP3)!.copyPropertyList(); free=(0..<depth+3).map{_ in cell()}; made=free.count
    }
    private func cell()->Cell {
        let w=size.x,h=size.y,row=IOSurfaceAlignProperty(kIOSurfaceBytesPerRow,w*4); let s=IOSurface(properties:[.width:w,.height:h,.bytesPerElement:4,.bytesPerRow:row,.pixelFormat:kCVPixelFormatType_32BGRA])!; if let space { IOSurfaceSetValue(s,kIOSurfaceColorSpace,space) }
        let t=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false); t.usage=[.renderTarget,.shaderRead]; t.storageMode = .shared; return Cell(s,dev.makeTexture(descriptor:t,iosurface:s,plane:0)!)
    }
    /// a blank cell and its place in line, or nil when enough is waiting
    func blank()->(Int,Cell)? { lock.lock(); defer {lock.unlock()}; guard next-take<depth else {return nil}; if made<depth+3,!free.contains(where:{!$0.surface.isInUse}) { free.append(cell()); made+=1 }; guard let i=free.firstIndex(where:{!$0.surface.isInUse}) else {return nil}; let c=free.remove(at:i); next+=1; return (next-1,c) }
    func done(_ n: Int,_ c: Cell) { lock.lock(); if c.texture.width==size.x,c.texture.height==size.y { if n>=take { ready.append((n,c)) } else { free.append(c) } }; lock.unlock() }
    func pop()->Cell? { lock.lock(); defer {lock.unlock()}; guard let i=ready.firstIndex(where:{$0.0==take}) else {return nil}; let c=ready.remove(at:i).1; take+=1; shown.append(c); if shown.count>2 { free.append(shown.removeFirst()) }; return c }
    var waiting: Int { lock.lock(); defer {lock.unlock()}; return ready.count }
    func flush() { lock.lock(); free += ready.map{$0.1}; ready=[]; take=next; lock.unlock() }
}

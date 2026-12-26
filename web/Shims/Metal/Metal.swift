// Metal, as far as Pelagia uses it, spoken to the browser's WebGPU. The renderer compiles against this unchanged.
@_exported import CWeb

public enum MTLPixelFormat: Int32,Sendable { case invalid=0,r8Unorm,rgba8Unorm,bgra8Unorm,r32Float,rgba16Float,rgba32Float,rg11b10Float,depth32Float }
public enum MTLStorageMode { case shared,managed,`private`,memoryless }
public enum MTLTextureType { case type2D,type2DArray,type3D,type2DMultisample }
public enum MTLCompareFunction: Int32 { case never=0,less,equal,lessEqual,greater,notEqual,greaterEqual,always }
public enum MTLBlendFactor: Int32 { case zero=0,one,sourceAlpha,oneMinusSourceAlpha }
public enum MTLLoadAction { case dontCare,load,clear }
public enum MTLStoreAction { case dontCare,store,multisampleResolve }
public enum MTLPrimitiveType: Int32 { case point=0,line,lineStrip,triangle,triangleStrip }
public enum MTLIndexType { case uint16,uint32 }
public enum MTLMathMode { case safe,relaxed,fast }
public enum MTLLanguageVersion { case version3_0,version3_1 }
public struct MTLTextureUsage: OptionSet,Sendable { public let rawValue: Int32; public init(rawValue: Int32) { self.rawValue=rawValue }; public static let shaderRead=Self(rawValue:1),shaderWrite=Self(rawValue:2),renderTarget=Self(rawValue:4) }
public struct MTLResourceOptions: OptionSet,Sendable { public let rawValue: Int32; public init(rawValue: Int32) { self.rawValue=rawValue }; public static let storageModeShared=Self([]),storageModePrivate=Self(rawValue:32) }
public struct MTLBarrierScope: OptionSet,Sendable { public let rawValue: Int32; public init(rawValue: Int32) { self.rawValue=rawValue }; public static let buffers=Self(rawValue:1),textures=Self(rawValue:2) }
public struct MTLSize { public var width,height,depth: Int; public init(width: Int,height: Int,depth: Int) { self.width=width; self.height=height; self.depth=depth } }
public struct MTLViewport { var x,y,w,h: Double; public init(originX: Double,originY: Double,width: Double,height: Double,znear: Double,zfar: Double) { x=originX; y=originY; w=width; h=height } }
public struct MTLScissorRect { var x,y,w,h: Int; public init(x: Int,y: Int,width: Int,height: Int) { self.x=x; self.y=y; w=width; h=height } }

public final class MTLCompileOptions { public var mathMode=MTLMathMode.fast,languageVersion=MTLLanguageVersion.version3_1; public init() {} }
public final class MTLFunction { public let name: String; init(_ n: String) { name=n } }
public final class MTLLibrary { public func makeFunction(name: String)->MTLFunction? { MTLFunction(name) } }

public final class MTLTextureDescriptor { public var pixelFormat=MTLPixelFormat.rgba8Unorm,width=1,height=1,depth=1,arrayLength=1,mipmapLevelCount=1,sampleCount=1,usage=MTLTextureUsage.shaderRead,storageMode=MTLStorageMode.private,textureType=MTLTextureType.type2D; public init() {} }
public final class MTLTexture {
    public let id: Int32,pixelFormat: MTLPixelFormat,width: Int,height: Int,depth: Int,arrayLength: Int; let owned: Bool
    init(_ t: MTLTextureDescriptor) { pixelFormat=t.pixelFormat; width=t.width; height=t.height; depth=t.depth; arrayLength=t.arrayLength; owned=true; id=web_tex(t.pixelFormat.rawValue,Int32(t.width),Int32(t.height),Int32(t.depth),t.textureType == .type2DArray ? Int32(t.arrayLength):0,Int32(t.mipmapLevelCount),Int32(t.sampleCount),t.usage.rawValue) }
    /// a texture the page owns: today's canvas
    public init(id: Int32,format: MTLPixelFormat,width: Int,height: Int) { self.id=id; pixelFormat=format; self.width=width; self.height=height; depth=1; arrayLength=1; owned=false }
    deinit { if owned { web_drop(id) } }
}
public final class MTLBuffer {
    let id: Int32; private let memory: UnsafeMutableRawPointer?
    init(_ n: Int,_ from: UnsafeRawPointer?,_ o: MTLResourceOptions) { if from==nil&&o==[] { let m=UnsafeMutableRawPointer.allocate(byteCount:n,alignment:16); m.initializeMemory(as:UInt8.self,repeating:0,count:n); memory=m } else { memory=nil }; id=web_buf(Int32(n),from,memory) }
    public func contents()->UnsafeMutableRawPointer { memory! }
    deinit { web_drop(id); memory?.deallocate() }
}
public final class MTLComputePipelineState { let id: Int32; init(_ f: MTLFunction) { id=web_kernel(f.name) }; public let threadExecutionWidth=8,maxTotalThreadsPerThreadgroup=64 }
public final class MTLRenderPipelineState { let id: Int32; init(_ d: MTLRenderPipelineDescriptor) { let c=d.colorAttachments.one; id=web_draws(d.vertexFunction!.name,d.fragmentFunction!.name,c.pixelFormat.rawValue,d.depthAttachmentPixelFormat.rawValue,Int32(d.rasterSampleCount),c.isBlendingEnabled ? 1:0,c.sourceRGBBlendFactor.rawValue,c.destinationRGBBlendFactor.rawValue) } }
public final class MTLDepthStencilDescriptor { public var depthCompareFunction=MTLCompareFunction.always,isDepthWriteEnabled=false; public init() {} }
public final class MTLDepthStencilState { let compare: MTLCompareFunction,write: Bool; init(_ d: MTLDepthStencilDescriptor) { compare=d.depthCompareFunction; write=d.isDepthWriteEnabled } }
public final class MTLRenderPipelineColorAttachmentDescriptor { public var pixelFormat=MTLPixelFormat.invalid,isBlendingEnabled=false,sourceRGBBlendFactor=MTLBlendFactor.one,destinationRGBBlendFactor=MTLBlendFactor.zero }
public final class MTLRenderPassColorAttachmentDescriptor { public var texture,resolveTexture: MTLTexture?,loadAction=MTLLoadAction.dontCare,storeAction=MTLStoreAction.store }
public final class MTLRenderPassDepthAttachmentDescriptor { public var texture: MTLTexture?,clearDepth=1.0,loadAction=MTLLoadAction.clear,storeAction=MTLStoreAction.dontCare }
/// one colour target is all a sea needs
public final class Attachments<T> { public let one: T; init(_ t: T) { one=t }; public subscript(_ i: Int)->T! { one } }
public final class MTLRenderPipelineDescriptor { public var vertexFunction,fragmentFunction: MTLFunction?,rasterSampleCount=1,depthAttachmentPixelFormat=MTLPixelFormat.invalid; public let colorAttachments=Attachments(MTLRenderPipelineColorAttachmentDescriptor()); public init() {} }
public final class MTLRenderPassDescriptor { public let colorAttachments=Attachments(MTLRenderPassColorAttachmentDescriptor()),depthAttachment: MTLRenderPassDepthAttachmentDescriptor!=MTLRenderPassDepthAttachmentDescriptor(); public init() {} }

public final class MTLDevice {
    public func makeCommandQueue()->MTLCommandQueue? { MTLCommandQueue() }
    /// the shaders were compiled ahead of time from this same source
    public func makeLibrary(source: String,options: MTLCompileOptions?) throws->MTLLibrary { MTLLibrary() }
    public func makeBuffer(length: Int,options: MTLResourceOptions=[])->MTLBuffer? { MTLBuffer(length,nil,options) }
    public func makeBuffer(bytes: UnsafeRawPointer,length: Int,options: MTLResourceOptions=[])->MTLBuffer? { MTLBuffer(length,bytes,options) }
    public func makeTexture(descriptor: MTLTextureDescriptor)->MTLTexture? { MTLTexture(descriptor) }
    public func makeComputePipelineState(function: MTLFunction) throws->MTLComputePipelineState { MTLComputePipelineState(function) }
    public func makeRenderPipelineState(descriptor: MTLRenderPipelineDescriptor) throws->MTLRenderPipelineState { MTLRenderPipelineState(descriptor) }
    public func makeDepthStencilState(descriptor: MTLDepthStencilDescriptor)->MTLDepthStencilState? { MTLDepthStencilState(descriptor) }
}
public func MTLCreateSystemDefaultDevice()->MTLDevice? { MTLDevice() }
public final class MTLCommandQueue { public var label: String?; public func makeCommandBuffer()->MTLCommandBuffer? { MTLCommandBuffer() } }

public final class MTLCommandBuffer {
    nonisolated(unsafe) private static var waiting=[Int32:MTLCommandBuffer](),next: Int32=1
    private var handlers=[(MTLCommandBuffer)->Void](); public private(set) var gpuStartTime=0.0,gpuEndTime=0.0; public let error: (any Error)?=nil
    public func makeComputeCommandEncoder()->MTLComputeCommandEncoder? { web_compute(); return MTLComputeCommandEncoder() }
    public func makeRenderCommandEncoder(descriptor d: MTLRenderPassDescriptor)->MTLRenderCommandEncoder? { let c=d.colorAttachments.one,z=d.depthAttachment!; web_pass(c.texture!.id,c.storeAction == .multisampleResolve ? c.resolveTexture!.id:0,z.texture?.id ?? 0,z.clearDepth); return MTLRenderCommandEncoder() }
    public func makeBlitCommandEncoder()->MTLBlitCommandEncoder? { MTLBlitCommandEncoder() }
    public func addCompletedHandler(_ f: @escaping (MTLCommandBuffer)->Void) { handlers.append(f) }
    public func commit() { if handlers.isEmpty { web_commit(0) } else { let t=Self.next; Self.next+=1; Self.waiting[t]=self; web_commit(t) } }
    /// a page can't stop and wait; the queue keeps everything in order, so nothing here needs it to
    public func waitUntilCompleted() {}
    public static func finished(_ ticket: Int32,_ start: Double,_ end: Double) { guard let b=waiting.removeValue(forKey:ticket) else {return}; b.gpuStartTime=start; b.gpuEndTime=end; for f in b.handlers { f(b) }; b.handlers=[] }
}
public final class MTLBlitCommandEncoder { public func generateMipmaps(for t: MTLTexture) { web_mips(t.id) }; public func endEncoding() { web_end() } }
public final class MTLComputeCommandEncoder {
    public func setComputePipelineState(_ p: MTLComputePipelineState) { web_pipe(p.id) }
    public func setTexture(_ t: MTLTexture?,index: Int) { web_set_tex(0,Int32(index),t?.id ?? 0) }
    public func setBuffer(_ b: MTLBuffer?,offset: Int,index: Int) { web_set_buf(0,Int32(index),b?.id ?? 0,Int32(offset)) }
    public func setBytes(_ p: UnsafeRawPointer,length: Int,index: Int) { web_set_bytes(0,Int32(index),p,Int32(length)) }
    public func setThreadgroupMemoryLength(_ n: Int,index: Int) {}
    public func memoryBarrier(scope: MTLBarrierScope) {}
    public func dispatchThreads(_ n: MTLSize,threadsPerThreadgroup t: MTLSize) { web_dispatch(1,Int32(n.width),Int32(n.height),Int32(n.depth),Int32(t.width),Int32(t.height),Int32(t.depth)) }
    public func dispatchThreadgroups(_ n: MTLSize,threadsPerThreadgroup t: MTLSize) { web_dispatch(0,Int32(n.width),Int32(n.height),Int32(n.depth),Int32(t.width),Int32(t.height),Int32(t.depth)) }
    public func endEncoding() { web_end() }
}
public final class MTLRenderCommandEncoder {
    public func setRenderPipelineState(_ p: MTLRenderPipelineState) { web_pipe(p.id) }
    public func setDepthStencilState(_ d: MTLDepthStencilState?) { web_depth(d?.compare.rawValue ?? 7,d?.write==true ? 1:0) }
    public func setViewport(_ v: MTLViewport) { web_view(v.x,v.y,v.w,v.h) }
    public func setScissorRect(_ r: MTLScissorRect) { web_clip(Int32(r.x),Int32(r.y),Int32(r.w),Int32(r.h)) }
    public func setVertexTexture(_ t: MTLTexture?,index: Int) { web_set_tex(0,Int32(index),t?.id ?? 0) }
    public func setFragmentTexture(_ t: MTLTexture?,index: Int) { web_set_tex(1,Int32(index),t?.id ?? 0) }
    public func setVertexBuffer(_ b: MTLBuffer?,offset: Int,index: Int) { web_set_buf(0,Int32(index),b?.id ?? 0,Int32(offset)) }
    public func setVertexBytes(_ p: UnsafeRawPointer,length: Int,index: Int) { web_set_bytes(0,Int32(index),p,Int32(length)) }
    public func setFragmentBytes(_ p: UnsafeRawPointer,length: Int,index: Int) { web_set_bytes(1,Int32(index),p,Int32(length)) }
    public func drawPrimitives(type: MTLPrimitiveType,vertexStart: Int,vertexCount: Int) { web_draw(type.rawValue,Int32(vertexStart),Int32(vertexCount),0,0) }
    public func drawIndexedPrimitives(type: MTLPrimitiveType,indexCount: Int,indexType: MTLIndexType,indexBuffer: MTLBuffer,indexBufferOffset: Int) { web_draw(type.rawValue,0,Int32(indexCount),indexBuffer.id,Int32(indexBufferOffset)) }
    public func endEncoding() { web_end() }
}

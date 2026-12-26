import Foundation
import Metal
import simd
import QuartzCore

typealias F4=SIMD4<Float>
struct FrameU {
    var viewProj=simd_float4x4(1)
    var cam=F4(),right=F4(),up=F4(),fwd=F4(),sun=F4(),moon=F4(),moonB=F4(),wind=F4(),sea=F4(),L=F4(),foamThr=F4(),absorb=F4(),scatter=F4(),cloud=F4(),cloud2=F4(),air=F4(),bolt=F4(),grid=F4(),grid2=F4(),swe=F4(),swe2=F4(),res=F4(),cview=F4(),ctime=F4(),look=F4(),sand=F4(),sky3x=F4(),sky3y=F4(),sky3z=F4(),vp=F4(1,1,0,0),mssv=F4(),drift=F4()
    var tick=SIMD4<UInt32>()
}
struct Part { var a=F4(),b=F4() }
struct SpecU { var p=(Part(),Part(),Part(),Part(),Part()); var L=F4(),kmin=F4(),kmax=F4(),misc=F4(); var seed=SIMD2<UInt32>(); var pad=SIMD2<UInt32>() }

struct Quality { var scale: Float=1; var msaa=1; var rows=640; var cols=380; var cloudW=1536; var cloudH=512; var cloudFrames=128
    static let eco=Quality(scale:0.72,msaa:1,rows:400,cols:280,cloudW:1152,cloudH:400,cloudFrames:100), balanced=Quality(), ultra=Quality(scale:1.25,msaa:1,rows:640,cols:460,cloudW:2048,cloudH:640,cloudFrames:128) }

final class Renderer {
    let dev: MTLDevice, q: MTLCommandQueue, lib: MTLLibrary
    var quality: Quality
    private var cps: [String:MTLComputePipelineState]=[:]
    private var pWater,pSand,pSky,pStar,pSpray,pUnder,pPlanet: MTLRenderPipelineState!, posts: [MTLPixelFormat:MTLRenderPipelineState]=[:]
    private var dsWrite,dsTest,dsNone: MTLDepthStencilState!
    // sim
    private let h0: MTLBuffer, spec: MTLBuffer, probe: MTLBuffer, starBuf: MTLBuffer; private let starCount: Int
    private var disp,slope: MTLTexture!, mom: [MTLTexture]=[], momI=0
    private var trans,multi,skyv: MTLTexture!, noise,detail,foamT,env,shadow: MTLTexture!
    private var cv: [MTLTexture]=[], cd: [MTLTexture]=[], cset=[0,1,2], cslice=0, ctA=0.0, ctB=0.0, ctC=0.0, cloudU=FrameU(), cloudsPrimed=false
    private var bed,swD: MTLTexture!, swe: [MTLTexture]=[], swF: [MTLTexture]=[], swV: [MTLTexture]=[], sI=0, fI=0; private(set) var sweAge=0.0
    // targets
    private var hdr,msC,msD,bloom,glow: MTLTexture!, idx: MTLBuffer!, idxN=0, size=SIMD2<Int>(0,0)
    var frame: UInt32=0; var u=FrameU(); private var lastSky=SIMD3<Float>(9,9,9), lastHaze: Float = -1, frameEnv = -999
    private(set) var gpuMs=0.0; let ring=DispatchSemaphore(value:3)
    static let L=F4(2731,431,67.3,10.9); static let nx=512,nz=512; static let dx: Float=0.625

    init(_ d: MTLDevice,quality: Quality) throws {
        dev=d; self.quality=quality; q=d.makeCommandQueue()!; q.label="pelagia"
        let dir=Paths.resourceDir.appendingPathComponent("Shaders"); let files=try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).filter{$0.pathExtension=="metal"}.sorted{$0.lastPathComponent<$1.lastPathComponent}
        let src=try files.map{"#line 1 \"\($0.lastPathComponent)\"\n"+(try String(contentsOf:$0,encoding:.utf8))}.joined(separator:"\n")
        let o=MTLCompileOptions(); if #available(macOS 15.0,*) { o.mathMode = .fast }; o.languageVersion = .version3_1; lib=try d.makeLibrary(source:src,options:o)
        let N=256; h0=d.makeBuffer(length:N*N*4*16,options:.storageModePrivate)!; spec=d.makeBuffer(length:N*N*4*16,options:.storageModePrivate)!; probe=d.makeBuffer(length:256,options:.storageModeShared)!; memset(probe.contents(),0,256)
        let st=Astro.starTable; starCount=st.count; starBuf=d.makeBuffer(bytes:st,length:st.count*16)!
        for n in ["atmTransmittance","atmMulti","atmSky","oceanInit","oceanEvolve","oceanFFT","oceanResolve","oceanStats","oceanProbe","bakeNoise","bakeDetail","cloudView","cloudDome","envBuild","cloudShadow","sweBed","sweReset","sweMom","sweMass","sweFoam","bakeFoam","bloomDown","bloomMix"] { cps[n]=try d.makeComputePipelineState(function:fn(n)) }
        func depth(_ w: Bool,_ c: MTLCompareFunction)->MTLDepthStencilState { let x=MTLDepthStencilDescriptor(); x.depthCompareFunction=c; x.isDepthWriteEnabled=w; return d.makeDepthStencilState(descriptor:x)! }
        dsWrite=depth(true,.greater); dsTest=depth(false,.greaterEqual); dsNone=depth(false,.always)
        disp=tex(.rgba16Float,N,N,arr:4,mips:true); slope=tex(.rgba16Float,N,N,arr:4,mips:true); mom=[tex(.rgba16Float,N,N,arr:4,mips:true),tex(.rgba16Float,N,N,arr:4,mips:true)]
        trans=tex(.rgba16Float,256,64); multi=tex(.rgba16Float,32,32); skyv=tex(.rgba16Float,160,160,arr:2); noise=tex(.rgba8Unorm,128,128,depth:128,mips:true); detail=tex(.rgba8Unorm,32,32,depth:32,mips:true); foamT=tex(.rgba8Unorm,1024,1024,mips:true); env=tex(.rgba16Float,512,128,mips:true); shadow=tex(.r8Unorm,192,192)
        for _ in 0..<3 { cd.append(tex(.rgba16Float,512,128)) }
        try rebuild(); bake()
    }
    func fn(_ n: String)->MTLFunction { guard let f=lib.makeFunction(name:n) else { fatalError("no shader \(n)") }; return f }
    func tex(_ f: MTLPixelFormat,_ w: Int,_ h: Int,depth: Int=1,arr: Int=0,mips: Bool=false,usage: MTLTextureUsage=[.shaderRead,.shaderWrite],storage: MTLStorageMode = .private,samples: Int=1)->MTLTexture {
        let t=MTLTextureDescriptor(); t.pixelFormat=f; t.width=w; t.height=h; t.usage=usage; t.storageMode=storage
        if samples>1 { t.textureType = .type2DMultisample; t.sampleCount=samples } else if depth>1 { t.textureType = .type3D; t.depth=depth } else if arr>0 { t.textureType = .type2DArray; t.arrayLength=arr }
        if mips { t.mipmapLevelCount=Int(log2(Double(max(w,h))))+1 }; return dev.makeTexture(descriptor:t)!
    }
    /// everything that depends on quality
    func rebuild() throws {
        let s=quality.msaa
        func pipe(_ v: String,_ f: String,blend: Int)throws->MTLRenderPipelineState { let p=MTLRenderPipelineDescriptor(); p.vertexFunction=fn(v); p.fragmentFunction=fn(f); p.rasterSampleCount=s; p.depthAttachmentPixelFormat = .depth32Float; let c=p.colorAttachments[0]!; c.pixelFormat = .rg11b10Float
            if blend>0 { c.isBlendingEnabled=true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = blend==1 ? .oneMinusSourceAlpha : .one }; return try dev.makeRenderPipelineState(descriptor:p) }
        pWater=try pipe("waterVS","waterFS",blend:1); pSand=try pipe("sandVS","sandFS",blend:0); pSky=try pipe("fsVS","skyFS",blend:0); pStar=try pipe("starVS","starFS",blend:2); pSpray=try pipe("sprayVS","sprayFS",blend:1); pUnder=try pipe("fsVS","underFS",blend:0); pPlanet=try pipe("fsVS","planetFS",blend:0)
        cv=(0..<3).map{_ in tex(.rgba16Float,quality.cloudW,quality.cloudH)}; cloudsPrimed=false
        let R=quality.rows,C=quality.cols; var ix=[UInt32](); ix.reserveCapacity(R*(2*C+3)); for r in 0..<R { for c in 0...C { ix.append(UInt32((r+1)*(C+1)+c)); ix.append(UInt32(r*(C+1)+c)) }; ix.append(0xffffffff) }
        idxN=ix.count; idx=dev.makeBuffer(bytes:ix,length:ix.count*4)!; hdr=nil
    }
    func post(_ f: MTLPixelFormat)->MTLRenderPipelineState { if let p=posts[f] {return p}; let p=MTLRenderPipelineDescriptor(); p.vertexFunction=fn("postVS"); p.fragmentFunction=fn("postFS"); p.colorAttachments[0].pixelFormat=f; let s=try! dev.makeRenderPipelineState(descriptor:p); posts[f]=s; return s }
    /// dynamic resolution: the target never reallocates, only the active viewport moves
    var dyn: Float=1
    /// soft scenes need fewer pixels: the underwater view is all gradients, and the drone's foam is upscaled cleanly
    var viewScale: Float=1 { didSet { if viewScale != oldValue,full.x>0 { applyViewport() } } }
    private var full=SIMD2<Int>(0,0), out=SIMD2<Int>(0,0)
    func setDyn(_ d: Float) { dyn=d; applyViewport() }
    /// wait for every frame in flight, run f, carry on
    func idle(_ f: ()->Void) { for _ in 0..<3 {ring.wait()}; f(); for _ in 0..<3 {ring.signal()} }
    private func applyViewport() { let k=dyn*viewScale; let w=max(64,Int(Float(full.x)*k)/2*2),h=max(64,Int(Float(full.y)*k)/2*2); size=SIMD2(w,h); u.vp=F4(Float(w)/Float(full.x),Float(h)/Float(full.y),u.vp.z,u.vp.w); u.res=F4(Float(w),Float(h),Float(out.x),Float(out.y)) }
    func resize(_ outW: Int,_ outH: Int,panel: Int?=nil) {
        let b=Float(panel ?? outW)/Float(outW)*quality.scale; let w=max(64,Int(Float(outW)*b)/2*2),h=max(64,Int(Float(outH)*b)/2*2); out=SIMD2(outW,outH); if full==SIMD2(w,h)&&hdr != nil {applyViewport(); return}; full=SIMD2(w,h); applyViewport()
        hdr=tex(.rg11b10Float,w,h,usage:[.renderTarget,.shaderRead]); if quality.msaa>1 { msC=tex(.rg11b10Float,w,h,usage:.renderTarget,storage:.memoryless,samples:quality.msaa) } else { msC=nil }
        msD=tex(.depth32Float,w,h,usage:.renderTarget,storage:.memoryless,samples:quality.msaa); bloom=tex(.rgba16Float,w/3,h/3,mips:true); glow=tex(.rg11b10Float,w/6,h/6)
    }
    // ── compute helpers ──
    private func run(_ e: MTLComputeCommandEncoder,_ n: String,_ t: [MTLTexture?],_ g: MTLSize,_ f: inout FrameU,at: Int=0,extra: (()->Void)?=nil) {
        let p=cps[n]!; e.setComputePipelineState(p); for (i,x) in t.enumerated() { e.setTexture(x,index:i) }; e.setBytes(&f,length:MemoryLayout<FrameU>.stride,index:at); extra?()
        let w=p.threadExecutionWidth,h=max(1,min(8,p.maxTotalThreadsPerThreadgroup/w)); e.dispatchThreads(g,threadsPerThreadgroup:g.depth>1&&g.height==1 ? MTLSize(width:w,height:1,depth:1):MTLSize(width:w,height:h,depth:1))
    }
    private func sz(_ t: MTLTexture)->MTLSize { MTLSize(width:t.width,height:t.height,depth:max(t.depth,t.arrayLength)) }
    private func mips(_ cb: MTLCommandBuffer,_ t: [MTLTexture]) { let b=cb.makeBlitCommandEncoder()!; t.forEach{b.generateMipmaps(for:$0)}; b.endEncoding() }

    private func bake() {
        let cb=q.makeCommandBuffer()!; let e=cb.makeComputeCommandEncoder()!; run(e,"bakeNoise",[noise],sz(noise),&u); run(e,"bakeDetail",[detail],sz(detail),&u); run(e,"bakeFoam",[foamT],sz(foamT),&u); e.endEncoding(); mips(cb,[noise,detail,foamT]); cb.commit(); cb.waitUntilCompleted()
    }
    private func ensureSurf() {
        guard bed==nil else {return}; let n=Self.nx,m=Self.nz; bed=tex(.r32Float,n,m); swD=tex(.rgba16Float,n,m,mips:true); swe=(0..<2).map{_ in tex(.rgba32Float,n,m)}; swF=(0..<2).map{_ in tex(.rgba16Float,n,m)}; swV=(0..<2).map{_ in tex(.rgba16Float,n,m)}
        let cb=q.makeCommandBuffer()!; let e=cb.makeComputeCommandEncoder()!; run(e,"sweBed",[bed],sz(bed),&u); e.memoryBarrier(scope:.textures); for k in 0..<2 { run(e,"sweReset",[swe[k],swF[k],swV[k],bed],sz(bed),&u) }; e.endEncoding(); cb.commit(); sweAge=0
    }
    /// release the surf-zone solver when no coast is in view
    private var bedTide: Float = -99
    func dropSurf() { bedTide = -99; bed=nil; swe=[]; swF=[]; swV=[]; swD=nil; sweAge=0 }

    // ── the sea itself ──
    var specU=SpecU(), specDirty=true
    private func simulate(_ cb: MTLCommandBuffer,dt: Double) {
        let e=cb.makeComputeCommandEncoder()!; let N=256; let full=MTLSize(width:N,height:N,depth:4)
        if specDirty { e.setComputePipelineState(cps["oceanInit"]!); e.setBuffer(h0,offset:0,index:0); e.setBytes(&specU,length:MemoryLayout<SpecU>.stride,index:1); e.dispatchThreads(full,threadsPerThreadgroup:MTLSize(width:32,height:8,depth:1)); specDirty=false }
        e.setComputePipelineState(cps["oceanEvolve"]!); e.setBuffer(h0,offset:0,index:0); e.setBuffer(spec,offset:0,index:1); e.setBytes(&u,length:MemoryLayout<FrameU>.stride,index:2); e.dispatchThreads(full,threadsPerThreadgroup:MTLSize(width:32,height:8,depth:1))
        e.setComputePipelineState(cps["oceanFFT"]!); e.setBuffer(spec,offset:0,index:0); e.setThreadgroupMemoryLength(N*32,index:0); e.setThreadgroupMemoryLength(N*32,index:1)
        for a in 0..<2 { var ax=UInt32(a); e.setBytes(&ax,length:4,index:1); e.dispatchThreadgroups(MTLSize(width:1,height:N,depth:4),threadsPerThreadgroup:MTLSize(width:64,height:1,depth:1)) }
        momI^=1; var pr=F4(Float(dt),7,0,0)
        e.setComputePipelineState(cps["oceanResolve"]!); e.setBuffer(spec,offset:0,index:0); e.setBytes(&u,length:MemoryLayout<FrameU>.stride,index:1); e.setBytes(&pr,length:16,index:2); e.setTexture(disp,index:0); e.setTexture(slope,index:1); e.setTexture(mom[momI],index:2); e.setTexture(mom[momI^1],index:3); e.dispatchThreads(full,threadsPerThreadgroup:MTLSize(width:32,height:8,depth:1))
        e.setComputePipelineState(cps["oceanProbe"]!); e.setBuffer(probe,offset:0,index:0); e.setBytes(&u,length:MemoryLayout<FrameU>.stride,index:1); e.setTexture(disp,index:0); e.dispatchThreads(MTLSize(width:1,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:1,height:1,depth:1)); e.endEncoding()
        mips(cb,[disp,slope,mom[momI]])
    }
    private func surf(_ cb: MTLCommandBuffer,dt: Double) {
        let n=max(1,Int(ceil(dt/(u.sea.y>2.2 ? 0.0172:0.0345)))); var p=F4(Float(dt)/Float(n),u.cam.w,0,0); let e=cb.makeComputeCommandEncoder()!; if abs(u.sea.x-bedTide)>0.008 { bedTide=u.sea.x; run(e,"sweBed",[bed],sz(bed),&u) }
        for _ in 0..<n { run(e,"sweMom",[swe[sI],swe[sI^1],bed],sz(bed),&u){e.setBytes(&p,length:16,index:1)}; sI^=1; run(e,"sweMass",[swe[sI],swe[sI^1],bed,disp],sz(bed),&u){e.setBytes(&p,length:16,index:1)}; sI^=1 }
        p.z=p.x; p.x=Float(dt); run(e,"sweFoam",[swe[sI],swF[fI],swF[fI^1],swV[fI],swV[fI^1],swe[sI^1],swD],sz(bed),&u){e.setBytes(&p,length:16,index:1)}; fI^=1; e.endEncoding(); mips(cb,[swD]); sweAge+=dt
    }
    private func clouds(_ e: MTLComputeCommandEncoder,_ start: Int) {
        let c=cset[2]; let st=start<0 ? 1:quality.cloudFrames; for (n,t) in [("cloudView",cv[c]),("cloudDome",cd[c])] { let rows=(t.height+st-1)/st; var s=SIMD4<UInt32>(UInt32(max(0,start)),UInt32(rows),UInt32(st),0)
            run(e,n,[t,noise,detail,trans,skyv],MTLSize(width:t.width,height:rows,depth:1),&cloudU){e.setBytes(&s,length:16,index:1)} }
    }
    private func rotateClouds() { cset=[cset[1],cset[2],cset[0]]; ctA=ctB; ctB=ctC }
    var needsCloudReset: Bool { get {!cloudsPrimed} set { if newValue {cloudsPrimed=false} } }

    private func atmosphere(_ cb: MTLCommandBuffer,now: Double,wind: Bool) {
        let s=SIMD3(u.sun.x,u.sun.y,u.sun.z); let moved=simd_distance(s,lastSky)>0.0009; let hz=abs(u.air.x-lastHaze)>0.01; let e=cb.makeComputeCommandEncoder()!
        if hz { run(e,"atmTransmittance",[trans],sz(trans),&u); e.memoryBarrier(scope:.textures); run(e,"atmMulti",[multi,trans],sz(multi),&u); e.memoryBarrier(scope:.textures); lastHaze=u.air.x }
        if hz||moved { run(e,"atmSky",[skyv,trans,multi],MTLSize(width:160,height:160,depth:2),&u); lastSky=s; e.memoryBarrier(scope:.textures) }
        if u.sand.w != 6 {
            if !cloudsPrimed { cloudU=u; ctC=now; clouds(e,-1); rotateClouds(); clouds(e,-1); rotateClouds(); ctA=now; ctB=now; ctC=now; cloudU=u; cslice=0; cloudsPrimed=true; frameEnv = -999 }
            else { let n=quality.cloudFrames; if cslice>=n { rotateClouds(); ctC=now; cloudU=u; cslice=0 }; clouds(e,cslice); cslice+=1 }
            u.cview.w=min(1,Float(cslice)/Float(quality.cloudFrames)); u.ctime.x=Float(now-ctA); u.ctime.y=Float(now-ctB)
            let due=Int(frame)-frameEnv>=10||u.air.w>0.02
            if due { e.memoryBarrier(scope:.textures); run(e,"envBuild",[env,cd[cset[0]],cd[cset[1]],skyv],MTLSize(width:512,height:128,depth:1),&u); if Int(frame)-frameEnv>=10 { run(e,"cloudShadow",[shadow,noise,detail],sz(shadow),&u); frameEnv=Int(frame) } }
            e.endEncoding(); if due { mips(cb,[env]) }
        } else { e.endEncoding() }
    }
    func surfaceHeight()->Float { probe.contents().load(as:Float.self) }
    func surfaceSlope()->SIMD2<Float> { let p=probe.contents().assumingMemoryBound(to:Float.self); return SIMD2(p[1],p[2]) }

    /// advance the simulation without drawing (warm-up)
    func step(dt: Double,now: Double,coast: Bool) { let cb=q.makeCommandBuffer()!; if coast {ensureSurf()}; simulate(cb,dt:dt); if coast {surf(cb,dt:dt)}; cb.commit(); frame&+=1; if frame%64==0 { cb.waitUntilCompleted() } }

    func draw(dt: Double,now: Double,targets: [(MTLTexture,CAMetalDrawable?)],at: Double=0,wait: Bool=false,done: (()->Void)?=nil) {
        frame&+=1; u.tick.y=frame; let kind=ViewKind(rawValue:Int(u.sand.w)) ?? .open; let coast=u.swe.w>0.5
        var cb=q.makeCommandBuffer()!; if coast { ensureSurf() }
        func cut(_ n: String) { guard profiling else {return}; cb.commit(); cb.waitUntilCompleted(); prof[n,default:[]].append((cb.gpuEndTime-cb.gpuStartTime)*1000); cb=q.makeCommandBuffer()! }
        if kind != .orbit { simulate(cb,dt:dt); cut("sea"); if coast { surf(cb,dt:dt); cut("surf") } }
        atmosphere(cb,now:now,wind:true); cut("sky")
        let rp=MTLRenderPassDescriptor(); let ms=quality.msaa>1; rp.colorAttachments[0].texture=ms ? msC:hdr; if ms { rp.colorAttachments[0].resolveTexture=hdr; rp.colorAttachments[0].storeAction = .multisampleResolve } else { rp.colorAttachments[0].storeAction = .store }
        rp.colorAttachments[0].loadAction = .dontCare; rp.depthAttachment.texture=msD; rp.depthAttachment.clearDepth=0; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.storeAction = .dontCare
        let r=cb.makeRenderCommandEncoder(descriptor:rp)!; let ul=MemoryLayout<FrameU>.stride; r.setViewport(MTLViewport(originX:0,originY:0,width:Double(size.x),height:Double(size.y),znear:0,zfar:1)); r.setScissorRect(MTLScissorRect(x:0,y:0,width:size.x,height:size.y)); r.setFragmentBytes(&u,length:ul,index:0); r.setVertexBytes(&u,length:ul,index:0)
        func ft(_ t: [MTLTexture?]) { for (i,x) in t.enumerated() { r.setFragmentTexture(x,index:i) } }
        switch kind {
        case .orbit: r.setRenderPipelineState(pPlanet); r.setDepthStencilState(dsNone); ft([trans,multi,noise]); r.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        case .under: r.setRenderPipelineState(pUnder); r.setDepthStencilState(dsNone); ft([disp,slope,env,trans,mom[momI],foamT,skyv,cv[cset[0]],cv[cset[1]],shadow]); r.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        default:
            r.setDepthStencilState(dsWrite)
            if coast { r.setRenderPipelineState(pSand); r.setVertexTexture(bed,index:0); ft([bed,env,trans,swF[fI],shadow,foamT,swD]); r.drawIndexedPrimitives(type:.triangleStrip,indexCount:idxN,indexType:.uint32,indexBuffer:idx,indexBufferOffset:0) }
            r.setRenderPipelineState(pWater); r.setVertexTexture(disp,index:0); r.setVertexTexture(coast ? swD:shadow,index:1); r.setVertexTexture(coast ? swF[fI]:shadow,index:2); r.setVertexTexture(coast ? swV[fI]:shadow,index:3); r.setVertexTexture(noise,index:4); r.setFragmentTexture(noise,index:10); ft([slope,mom[momI],env,trans,foamT,shadow,coast ? swD:shadow,coast ? swF[fI]:shadow,coast ? swV[fI]:shadow,coast ? bed:shadow]); r.drawIndexedPrimitives(type:.triangleStrip,indexCount:idxN,indexType:.uint32,indexBuffer:idx,indexBufferOffset:0)
            if kind != .aerial { r.setRenderPipelineState(pSky); r.setDepthStencilState(dsTest); ft([skyv,cv[cset[0]],cv[cset[1]],trans,env]); r.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
                if coast { r.setRenderPipelineState(pSpray); for (i,x) in [swD,swF[fI],env,trans,shadow].enumerated() { r.setVertexTexture(x,index:i) }; r.drawPrimitives(type:.point,vertexStart:0,vertexCount:26000) }
                if u.ctime.w>0.02 && u.cloud.x<0.9 { r.setRenderPipelineState(pStar); r.setVertexBuffer(starBuf,offset:0,index:1); r.drawPrimitives(type:.point,vertexStart:0,vertexCount:starCount) } }
        }
        r.endEncoding(); cut("scene")
        let e=cb.makeComputeCommandEncoder()!; run(e,"bloomDown",[hdr,bloom,env],MTLSize(width:bloom.width,height:bloom.height,depth:1),&u); e.endEncoding(); mips(cb,[bloom]); let g=cb.makeComputeCommandEncoder()!; run(g,"bloomMix",[bloom,glow],MTLSize(width:glow.width,height:glow.height,depth:1),&u); g.endEncoding(); cut("bloom")
        for (t,d) in targets { let p=MTLRenderPassDescriptor(); p.colorAttachments[0].texture=t; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store
            let r=cb.makeRenderCommandEncoder(descriptor:p)!; r.setRenderPipelineState(post(t.pixelFormat)); r.setVertexBytes(&u,length:ul,index:0); r.setFragmentBytes(&u,length:ul,index:0); var crop=SIMD2<Float>(1,1); let ha=Float(size.x)/Float(size.y),ta=Float(t.width)/Float(t.height); if ta>ha { crop.y=ha/ta } else { crop.x=ta/ha }; r.setVertexBytes(&crop,length:8,index:1); r.setVertexTexture(env,index:0); r.setFragmentTexture(hdr,index:0); r.setFragmentTexture(glow,index:1); r.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); r.endEncoding(); if let d { if at>0 { cb.present(d,atTime:at) } else { cb.present(d) } } }
        cut("post"); cb.addCompletedHandler{[weak self] c in self?.gpuMs=(c.gpuEndTime-c.gpuStartTime)*1000; if let er=c.error { FileHandle.standardError.write("GPU error: \(er)\n".data(using:.utf8)!) }; done?() }
        cb.commit(); if wait { cb.waitUntilCompleted() }
    }
    var profiling=false, prof=[String:[Double]]()
    func stats()->[Float] { let b=dev.makeBuffer(length:16,options:.storageModeShared)!; memset(b.contents(),0,16); let cb=q.makeCommandBuffer()!; let e=cb.makeComputeCommandEncoder()!; e.setComputePipelineState(cps["oceanStats"]!); e.setTexture(disp,index:0); e.setBuffer(b,offset:0,index:0); e.dispatchThreads(MTLSize(width:256,height:256,depth:4),threadsPerThreadgroup:MTLSize(width:32,height:8,depth:1)); e.endEncoding(); cb.commit(); cb.waitUntilCompleted(); let p=b.contents().assumingMemoryBound(to:Float.self); return (0..<4).map{p[$0]} }
}

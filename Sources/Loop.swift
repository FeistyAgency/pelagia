import AppKit
import Metal
import QuartzCore

/// Drives drawing from its own real-time thread, so menus, window scans and a busy machine can't hold up a frame.
final class RenderLoop: NSObject {
    private var thread: Thread!,link: CADisplayLink?; private let ready=DispatchSemaphore(value:0)
    var onFrame: ((Double)->Void)?
    override init() {
        super.init(); thread=Thread { [weak self] in Self.realtime(); let rl=RunLoop.current; rl.add(NSMachPort(),forMode:.default); self?.ready.signal(); while !Thread.current.isCancelled { autoreleasepool { _=rl.run(mode:.default,before:.distantFuture) } } }
        thread.name="pelagia.render"; thread.qualityOfService = .userInteractive; thread.stackSize=2<<20; thread.start(); ready.wait()
    }
    /// ask the scheduler for a small guaranteed slice every refresh, the way audio does
    private static func realtime() {
        var tb=mach_timebase_info_data_t(); mach_timebase_info(&tb); let ms=1e6*Double(tb.denom)/Double(tb.numer)
        var p=thread_time_constraint_policy_data_t(period:UInt32(16.6*ms),computation:UInt32(3.0*ms),constraint:UInt32(9.0*ms),preemptible:1); let n=mach_msg_type_number_t(MemoryLayout<thread_time_constraint_policy_data_t>.size/MemoryLayout<integer_t>.size)
        _=withUnsafeMutablePointer(to:&p){$0.withMemoryRebound(to:integer_t.self,capacity:Int(n)){thread_policy_set(mach_thread_self(),thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY),$0,n)}}
    }
    private final class Job: NSObject { let f: ()->Void; init(_ f: @escaping ()->Void) {self.f=f}; @objc func go() {f()} }
    private func on(_ f: @escaping ()->Void) { let j=Job(f); j.perform(#selector(Job.go),on:thread,with:nil,waitUntilDone:false) }
    func attach(_ v: NSView,fps: Int,paused: Bool) { let k=v.displayLink(target:self,selector:#selector(tick(_:))); k.preferredFrameRateRange=Self.range(fps); k.isPaused=paused; on { [self] in link?.invalidate(); k.add(to:.current,forMode:.default); link=k } }
    /// every frame is given an exact moment two frames ahead: a wallpaper can afford the wait, and the slack hides any hiccup
    @objc private func tick(_ l: CADisplayLink) { onFrame?(l.targetTimestamp) }
    func detach() { on { [self] in link?.invalidate(); link=nil } }
    func rate(_ f: Int) { on { [self] in link?.preferredFrameRateRange=Self.range(f) } }
    func pause(_ p: Bool) { on { [self] in link?.isPaused=p } }
    private static func range(_ f: Int)->CAFrameRateRange { CAFrameRateRange(minimum:Float(f),maximum:Float(f),preferred:Float(f)) }
}
/// How evenly frames reach the glass. Written to a file when Pelagia is started with --pace, for checking smoothness under load.
final class Pace { private var last=0.0,off=[Double](),up=0.0,skipped=0,g=[Double](),k: Float=1; private let lock=NSLock(); let on=CommandLine.arguments.contains("--pace")
    func gpu(_ m: Double,_ s: Float) { if on { lock.lock(); g.append(m); k=s; lock.unlock() } }
    /// hold: how many sixtieths the previous frame was meant to stay up
    func shown(_ hold: Int) {
        guard on else {return}; let t=CACurrentMediaTime(); lock.lock(); defer { lock.unlock() }; if last>0 { off.append((t-last)*1000-Double(hold)*1000/60); up+=t-last }; last=t; guard off.count>=300 else {return}
        let s=off.map{abs($0)}.sorted(); let late=off.filter{$0>8}.count; let gm=g.isEmpty ? 0:g.sorted()[g.count/2]
        FileHandle.standardError.write(String(format:"%@ %.1f fps  off-beat ms: median %.2f p99 %.2f max %.1f  late %d  waited %d  gpu %.1f  scale %.2f\n",ISO8601DateFormatter().string(from:Date()),300/up,s[150],s[297],s[299],late,skipped,gm,k).data(using:.utf8)!); g=[]; off=[]; up=0; skipped=0
    }
    func skip() { if on { lock.lock(); skipped+=1; lock.unlock() } }
}

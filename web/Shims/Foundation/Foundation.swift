// Swift's own FoundationEssentials, plus the few pieces of Foundation it leaves out that Pelagia needs.
// (All of Foundation works too; it just carries 40 MB of language data a wave has no use for.)
@_exported import FoundationEssentials
@_exported import WASILibc
import CWeb

public final class Bundle: Sendable { public static let main=Bundle(); public var resourceURL: URL? { URL(fileURLWithPath:"/app") } }

/// frames in flight are counted, never waited for: there is only one thread
public final class DispatchSemaphore { private var n: Int; public init(value: Int) { n=value }; public func wait() { n -= 1 }; @discardableResult public func signal()->Int { n+=1; return n }; public var free: Int { n } }

extension FileManager { public func contentsOfDirectory(at u: URL,includingPropertiesForKeys: [String]?) throws->[URL] { try contentsOfDirectory(atPath:u.path).map{u.appendingPathComponent($0)} } }

public struct FileHandle: Sendable { public static let standardError=FileHandle(); public func write(_ d: Data) { d.withUnsafeBytes { p in _=WASILibc.write(2,p.baseAddress,p.count) } } }

public final class URLResponse: Sendable {}
public final class URLSessionConfiguration: Sendable { public static let ephemeral=URLSessionConfiguration() }
public final class URLSession {
    nonisolated(unsafe) private static var waiting=[Int32:CheckedContinuation<Data,any Error>](),next: Int32=1; struct Offline: Error {}
    public init(configuration: URLSessionConfiguration) {}
    public func data(from u: URL) async throws->(Data,URLResponse) { let d=try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data,any Error>) in let t=Self.next; Self.next+=1; Self.waiting[t]=c; web_load(t,u.absoluteString) }; return (d,URLResponse()) }
    public static func loaded(_ ticket: Int32,_ d: Data?) { guard let c=waiting.removeValue(forKey:ticket) else {return}; if let d { c.resume(returning:d) } else { c.resume(throwing:Offline()) } }
}

public final class DateFormatter { public var timeZone=TimeZone.gmt,dateFormat="HH:mm"; public init() {}
    public func string(from d: Date)->String { let c=Calendar(identifier:.gregorian).dateComponents(in:timeZone,from:d); func two(_ n: Int?)->String { let v=n ?? 0; return v<10 ? "0\(v)":"\(v)" }; return dateFormat.replacing("HH",with:two(c.hour)).replacing("mm",with:two(c.minute)) } }

extension String {
    /// %@, %d, %% and %.nf: all this app ever prints
    public init(format f: String,_ a: Any...) { var o="",k=0,i=f.startIndex; func up(_ n: Int=1) { i=f.index(i,offsetBy:n) }
        while i<f.endIndex { guard f[i]=="%" else { o.append(f[i]); up(); continue }; up(); var p=6
            if f[i]=="." { up(); p=Int(String(f[i])) ?? 0; up() }
            switch f[i] { case "%": o.append("%"); case "f": o+=Self.fixed(a[k] as? Double ?? Double(a[k] as? Float ?? 0),p); k+=1; default: o+="\(a[k])"; k+=1 }; up() }; self=o }
    static func fixed(_ v: Double,_ p: Int)->String { let m=pow(10,Double(p)); let n=Int64((abs(v)*m).rounded(.toNearestOrEven)); let s=String(n); let z=String(repeating:"0",count:Swift.max(0,p+1-s.count))+s; let cut=z.index(z.endIndex,offsetBy:-p); return (v<0&&n != 0 ? "-":"")+z[..<cut]+(p>0 ? "."+z[cut...]:"") }
}

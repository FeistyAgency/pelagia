// The handful of simd functions Pelagia uses, for platforms without Apple's.
@_exported import Swift
import WASILibc
public struct simd_float4x4 {
    public var columns: (SIMD4<Float>,SIMD4<Float>,SIMD4<Float>,SIMD4<Float>)
    public init(_ d: Float) { columns=(SIMD4(d,0,0,0),SIMD4(0,d,0,0),SIMD4(0,0,d,0),SIMD4(0,0,0,d)) }
    public init(rows r: [SIMD4<Float>]) { func c(_ i: Int)->SIMD4<Float> { SIMD4(r[0][i],r[1][i],r[2][i],r[3][i]) }; columns=(c(0),c(1),c(2),c(3)) }
}
public func dot(_ a: SIMD2<Float>,_ b: SIMD2<Float>)->Float { (a*b).sum() }
public func simd_dot(_ a: SIMD3<Float>,_ b: SIMD3<Float>)->Float { (a*b).sum() }
public func simd_dot(_ a: SIMD3<Double>,_ b: SIMD3<Double>)->Double { (a*b).sum() }
public func simd_distance(_ a: SIMD3<Float>,_ b: SIMD3<Float>)->Float { let d=a-b; return simd_dot(d,d).squareRoot() }
public func simd_normalize(_ a: SIMD3<Float>)->SIMD3<Float> { a/simd_dot(a,a).squareRoot() }
public func simd_normalize(_ a: SIMD3<Double>)->SIMD3<Double> { a/simd_dot(a,a).squareRoot() }
public func simd_cross(_ a: SIMD3<Float>,_ b: SIMD3<Float>)->SIMD3<Float> { SIMD3(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x) }
public func simd_cross(_ a: SIMD3<Double>,_ b: SIMD3<Double>)->SIMD3<Double> { SIMD3(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x) }

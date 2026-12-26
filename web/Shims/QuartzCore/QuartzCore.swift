@_exported import Metal
import CWeb
public final class CAMetalDrawable { public let texture: MTLTexture; public init(_ t: MTLTexture) { texture=t } }
public func CACurrentMediaTime()->Double { cweb_seconds() }
extension MTLCommandBuffer { public func present(_ d: CAMetalDrawable) {}; public func present(_ d: CAMetalDrawable,atTime: Double) {} }

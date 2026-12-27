import CoreGraphics
import Foundation
import HQBuilding
import simd

public typealias Vec = SIMD3<Float>

/// The floor plan's x (east), y (to the far wall) and height are RealityKit's x, -z and y.
extension Vec {
    public init(_ point: Point, _ height: Double = 0) { self.init(Float(point.x), Float(height), Float(-point.y)) }
    /// The point of the floor plan under it.
    public var ground: Point { Point(Double(x), Double(-z)) }
}

extension simd_quatf {
    static let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    /// A turn on the floor, in the plan's degrees.
    init(turn: Double) { self.init(angle: Float(turn * .pi / 180), axis: Vec(0, 1, 0)) }
}

func blend(_ from: Vec, _ goal: Vec, _ share: Float) -> Vec { from + (goal - from) * share }
/// How much of the way to go in one step so that the movement looks the same at every frame rate.
func easing(_ rate: Double, _ seconds: Double) -> Float { Float(1 - exp(-rate * seconds)) }

extension CGColor {
    public static func hex(_ text: String, alpha: Double = 1) -> CGColor {
        let value = Int(text, radix: 16) ?? 0
        return CGColor(
            srgbRed: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255,
            blue: Double(value & 255) / 255, alpha: alpha)
    }
}

extension Department {
    /// The department's accent, for the badges.
    public var accent: CGColor { .hex(Hall.accents[self] ?? "5B6B7F") }
}

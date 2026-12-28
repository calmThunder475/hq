import CoreGraphics
import Foundation
import HQBuilding
import simd

/// Where the picture is taken from. Pure numbers, so that the overlay, clicks and tests use the same ones as the drawing.
public struct Lens: Equatable, Sendable {
    public var eye: Vec
    public var target: Vec
    /// Across the picture, at the shape the pictures were approved in (72 high for 100 wide).
    public var angle: Double

    public init(eye: Vec, target: Vec, angle: Double) {
        self.eye = eye
        self.target = target
        self.angle = angle
    }

    static let shape = 0.72

    /// Up and down, in radians, for a window of this shape. A wide window sees more at the sides, a tall one more floor.
    func height(_ size: CGSize) -> Double {
        let half = tan(angle / 2 * .pi / 180), shape = size.height / max(size.width, 1)
        return 2 * atan(half * max(Lens.shape, shape))
    }

    private struct Axes { let forward, right, above: Vec }

    private var basis: Axes {
        let forward = normalize(target - eye), right = normalize(cross(forward, Vec(0, 1, 0)))
        return Axes(forward: forward, right: right, above: cross(right, forward))
    }

    /// Where a place in the hall is in the picture, and how far away; nil behind the camera.
    public func project(_ place: Vec, _ size: CGSize) -> (point: CGPoint, distance: Double)? {
        let way = place - eye, axes = basis, deep = Double(dot(way, axes.forward))
        guard deep > 0.1, size.height > 0 else { return nil }
        let scale = size.height / 2 / tan(height(size) / 2) / deep
        return (
            CGPoint(
                x: size.width / 2 + Double(dot(way, axes.right)) * scale,
                y: size.height / 2 - Double(dot(way, axes.above)) * scale), deep
        )
    }

    /// The way into the hall through a point of the picture.
    public func ray(_ point: CGPoint, _ size: CGSize) -> Vec {
        let axes = basis, scale = tan(height(size) / 2) / (size.height / 2)
        let across = Float((point.x - size.width / 2) * scale), upward = Float((size.height / 2 - point.y) * scale)
        return normalize(axes.forward + axes.right * across + axes.above * upward)
    }

    /// Where that way meets the floor.
    public func floor(_ point: CGPoint, _ size: CGSize, height: Float = 0) -> Vec? {
        let way = ray(point, size)
        guard way.y < -1e-4 else { return nil }
        return eye + way * ((height - eye.y) / way.y)
    }

    func toward(_ goal: Lens, _ share: Double) -> Lens {
        Lens(
            eye: blend(eye, goal.eye, Float(share)), target: blend(target, goal.target, Float(share)),
            angle: angle + (goal.angle - angle) * share)
    }

    /// From above: the terrace would stand between the camera and what it looks at.
    var isUnderTheTerrace: Bool {
        let roof = Float(Deck.roof.height), box = Wing.terrace
        guard target.y < roof - 0.5 else { return false }
        guard eye.y > roof + 4 else { return true }
        let place = (eye + (target - eye) * ((eye.y - roof) / (eye.y - target.y))).ground
        return place.x > FloorPlan.west && place.x < box.right + 2 && place.y > box.near - 2
            && place.y < FloorPlan.long + 2
    }

    /// Inside the hall the whole building is drawn; from above, the roof and the near walls aren't.
    public func isInside(front: Double, under top: Float = 11) -> Bool {
        let ground = eye.ground
        return eye.y < top && Ways.isIndoors(ground, front: front)
    }
}

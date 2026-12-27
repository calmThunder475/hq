import Foundation
import HQBuilding
import simd

/// Down the slide from the wing's mezzanine to the play zone (owner change 15).
extension Camera {
    /// How long it takes, in seconds.
    static let sliding = 3.6
    /// The eyes of someone who sits.
    private static let seat: Float = 0.85

    /// They step onto it, and are down. With Reduce Motion the picture fades.
    mutating func slide(_ world: World) {
        let from = lens, begin = eye
        stand(at: Wing.slideEnd, world)
        (heading, nod) = (Wing.slideEnd.facing * .pi / 180, -0.02)
        (speed, passed, climb, aside) = (.zero, 0, nil, nil)
        guard !world.isStill else { return journey = .fade(from: from) }
        let bends = Wing.ride.map { Vec($0.point, $0.height) + Vec(0, Self.seat, 0) }
        journey = .slide(points: [begin] + bends + [eye], length: Self.sliding)
    }

    mutating func slide(_ points: [Vec], _ length: Double, _ seconds: Double) {
        passed += seconds
        guard passed < length else { return (journey, lens) = (nil, goal) }
        // Slow at the top, faster on the way, soft at the end.
        let part = passed / length, share = part * part * (3 - 2 * part)
        let place = Self.along(points, share), next = Self.along(points, min(1, share + 0.06))
        var way = next - place
        if simd_length(way) < 0.05 { way = goal.target - goal.eye }
        let end = Float(max(0, min(1, (part - 0.8) / 0.2)))
        way = blend(simd_normalize(way), simd_normalize(goal.target - goal.eye), end)
        lens = Lens(eye: place, target: place + simd_normalize(way), angle: goal.angle)
    }

    private static func along(_ points: [Vec], _ share: Double) -> Vec {
        let whole = share * Double(points.count - 1), index = min(points.count - 2, Int(whole))
        return blend(points[index], points[index + 1], Float(whole - Double(index)))
    }
}

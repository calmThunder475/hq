import Foundation
import HQBuilding
import RealityKit

/// The moment a body is drawn in: how long since the last one, and what the view needs.
struct Beat {
    /// Seconds that only grow while the office is on screen; it drives typing hands and slow blinks.
    var time: Double
    var passed: Double
    var still = false
    /// The owner's eyes, while they walk through the office.
    var guest: Vec?
    /// Who takes a little break now.
    var pastime: String?
    /// The overview draws everyone 15% larger.
    var scale: Float = 1
    /// How much higher than a normal desk theirs is.
    var raise = 0.0
}

/// What an employee looks like while doing something. A person and a robot follow the same `Figure`.
@MainActor protocol Body: AnyObject {
    var root: Entity { get }
    /// Where a mark over the head goes.
    var top: Float { get }
    /// The middle of the face, from where they stand, while they stand still.
    var face: Vec { get }
    func show(_ figure: Figure, _ beat: Beat)
}

/// The parts both looks share: standing somewhere, turning gently, fading, and what a figure's action asks for.
@MainActor class Placed {
    let root = Entity()
    private var facing: Double?
    private var shown = -1.0
    /// Since when the owner has been standing here, and how far the head is turned to them.
    fileprivate var met: Double?
    fileprivate(set) var look: Float = 0
    /// The head is still on its way, or nodding.
    fileprivate(set) var isGlancing = false

    func place(_ figure: Figure, _ beat: Beat, lift: Double = 0) {
        let goal = figure.spot.facing, now = facing ?? goal
        let turn = remainder(goal - now, 360)
        let next = beat.still ? goal : now + turn * Double(easing(9, beat.passed))
        facing = next
        root.position = Vec(figure.spot.point, figure.height + FloorPlan.flat + lift)
        root.orientation = simd_quatf(turn: next)
        root.scale = Vec(repeating: beat.scale)
        if figure.presence != shown {
            shown = figure.presence
            root.isEnabled = shown > 0.01
            root.components.set(OpacityComponent(opacity: Float(shown)))
            if shown >= 1 { root.components.remove(OpacityComponent.self) }
        }
    }

    /// Whether the turn is done, so that the picture can rest.
    func isSettled(_ figure: Figure) -> Bool { abs(remainder(figure.spot.facing - (facing ?? 0), 360)) < 0.5 }
}

extension Placed {
    /// Someone the owner walks up to looks at them and nods once. The hands go on with the work.
    func glance(_ figure: Figure, _ beat: Beat) -> (turn: Float, nod: Float) {
        let isMet =
            beat.guest.map { guest in
                simd_distance(Vec(guest.x, 0, guest.z), Vec(root.position.x, 0, root.position.z)) < 1.9
                    && abs(guest.y - root.position.y - 1.65) < 1 && !figure.isTravelling
            } ?? false
        met = isMet ? (met ?? beat.time) : nil
        var goal: Float = 0
        if isMet, let guest = beat.guest {
            let way = root.orientation.inverse.act(guest - root.position)
            goal = max(-1.25, min(1.25, atan2(-way.x, -way.z)))
        }
        look = beat.still ? goal : look + (goal - look) * easing(6, beat.passed)
        let since = met.map { beat.time - $0 - 0.45 } ?? -1
        let nod = beat.still || since < 0 || since > 0.7 ? 0 : Float(sin(since / 0.7 * .pi)) * -0.28
        isGlancing = !beat.still && (abs(goal - look) > 0.01 || (met != nil && since < 0.7))
        return (look, nod)
    }
}

extension Figure {
    private func rest(_ number: Int) -> FloorPlan.Rest? {
        FloorPlan.rests.indices.contains(number) ? FloorPlan.rests[number] : nil
    }
    /// The place of their break, once they are there.
    var rest: FloorPlan.Rest? {
        guard case .rest(let number) = doing.place, errands.isEmpty, !isTravelling else { return nil }
        return rest(number)
    }
    /// A chair, a sofa, or a dock that lifts a robot: anywhere the body changes when it has arrived.
    var hasSeat: Bool {
        guard errands.isEmpty else { return false }
        switch doing.place {
        case .desk, .meeting, .training: return true
        case .rest(let number): return rest(number)?.sits == true
        case .outbox, .visiting, .charging, .home: return false
        }
    }
    /// Only at a desk or a table does a robot rise on its column.
    var isAtTable: Bool {
        switch doing.place {
        case .desk, .meeting, .training: errands.isEmpty
        default: false
        }
    }
    /// Has arrived and does what they came for.
    var isThere: Bool { settled >= 1 && !isTravelling && pausing <= 0 }
    /// 0 to 1, with a soft start and end.
    var seated: Double { settled * settled * (3 - 2 * settled) }
}

/// Little breaks for whoever has no task: one of them at a time, for a few seconds every minute and a half (A7).
enum Pastime {
    static let length = 4.0, every = 90.0

    static func isOn(_ figure: Figure, _ beat: Beat) -> Bool { beat.pastime == figure.id && !beat.still }

    /// Whose turn it is, if anyone's.
    static func turn(_ figures: [Figure], _ time: Double) -> String? {
        guard time.truncatingRemainder(dividingBy: every) < length else { return nil }
        let free = figures.filter { $0.doing.mayIdle && $0.isThere && $0.presence >= 1 }.map(\.id).sorted()
        return free.isEmpty ? nil : free[Int(time / every) % free.count]
    }
}

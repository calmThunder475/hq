import Foundation
import HQBuilding
import RealityKit

/// Small things that happen once: a grey puff at an error, and a new robot's crate.
@MainActor final class Effects {
    let root = Entity()
    private let pieces: Pieces
    private var puffs: [(entity: Entity, age: Double)] = []
    private var crate: Crate?

    private struct Crate {
        let entity: Entity
        let worker: String
        var age = 0.0
    }

    init(_ pieces: Pieces) { self.pieces = pieces }

    var isMoving: Bool { !puffs.isEmpty || crate != nil }

    func puff(at place: Vec) {
        let entity = Entity()
        for (index, spot) in [Vec(0, 0, 0), Vec(0.13, 0.05, 0.02), Vec(-0.12, 0.07, -0.03), Vec(0.02, 0.15, 0.04)]
            .enumerated()
        {
            let ball = ModelEntity(
                mesh: .generateSphere(radius: 0.13 - Float(index) * 0.015), materials: [pieces.flat("A9A8A4", 0.95)])
            ball.position = spot
            entity.addChild(ball)
        }
        entity.position = place
        root.addChild(entity)
        puffs.append((entity, 0))
    }

    func openCrate(for worker: String) {
        crate?.entity.removeFromParent()
        let entity = pieces.copy("crate")
        entity.position = Vec(FloorPlan.crate.point, FloorPlan.flat)
        // The model opens towards the entrance; the robot rolls out the way it faces.
        entity.orientation = simd_quatf(turn: FloorPlan.crate.facing - 180)
        root.addChild(entity)
        crate = Crate(entity: entity, worker: worker)
    }

    func step(_ seconds: Double, _ crowd: Crowd) {
        for index in puffs.indices {
            puffs[index].age += seconds
            let share = Float(min(1, puffs[index].age / 1.1))
            puffs[index].entity.scale = Vec(repeating: 0.5 + share * 0.9)
            puffs[index].entity.position.y += Float(seconds) * 0.35
            puffs[index].entity.components.set(OpacityComponent(opacity: 0.75 * (1 - share)))
        }
        for puff in puffs where puff.age >= 1.1 { puff.entity.removeFromParent() }
        puffs.removeAll { $0.age >= 1.1 }
        guard var now = crate else { return }
        now.age += seconds
        // The front folds down and is the ramp.
        let share = Float(max(0, min(1, (now.age - 0.6) / 1.0))), foot = Vec(0, 0.12, 0.56)
        let turn = simd_quatf(angle: share * share * (3 - 2 * share) * 1.66, axis: Vec(1, 0, 0))
        if let front = now.entity.part("front") {
            front.orientation = turn
            front.position = foot - turn.act(foot)
        }
        let isOut = crowd.figures[now.worker].map { $0.spot.point.distance(to: FloorPlan.crate.point) > 2.5 } ?? true
        if isOut, now.age > Crowd.unpacking + 2 {
            now.entity.removeFromParent()
            crate = nil
        } else {
            crate = now
        }
    }
}

/// The company dog: beside whoever has worked longest, asleep on the lounge's rug when nobody does. It never means
/// anything, and it fades from place to place.
@MainActor final class Dog {
    let root = Entity()
    private let standing: Entity
    private let nap: Entity
    private var goal: Spot?
    private var spot: Spot?
    private var presence = 1.0
    static let bed = Spot(FloorPlan.zone("lounge").cell.center + Point(-1.15, 0.75), facing: 60)

    init(_ pieces: Pieces) {
        standing = pieces.copy("dog")
        nap = pieces.copy("dog_nap")
        root.addChild(standing)
        root.addChild(nap)
        place()
    }

    var isMoving: Bool { spot != goal || presence < 1 }

    func go(to next: Spot?, at crowd: Crowd) { goal = next }

    private func place() {
        let now = spot ?? Self.bed
        root.position = Vec(now.point, now.deck.height + FloorPlan.flat)
        root.orientation = simd_quatf(turn: now.facing)
        standing.isEnabled = spot != nil
        nap.isEnabled = spot == nil
    }

    func step(_ seconds: Double, still: Bool) {
        guard isMoving else { return }
        presence = max(0, min(1, presence + (spot != goal ? -1 : 1) * seconds / 0.5))
        if presence <= 0 {
            spot = goal
            place()
        }
        root.components.set(OpacityComponent(opacity: Float(presence)))
        if presence >= 1 { root.components.remove(OpacityComponent.self) }
    }
}

/// The coffee drone (owner change 15): it waits with a cup beside whoever has worked longest without a break, and on the
/// coffee bar when nobody does. It fades from place to place and never moves around someone who works.
@MainActor final class Drone {
    let root = Entity()
    private var goal: Vec?
    private var turn = 0.0
    private var place: Vec?
    private var presence = 0.0
    /// On the coffee bar, and how high it hovers beside a desk.
    static let base = Vec(Point(11.2, 49.0), 1.34), high = 1.62

    init(_ pieces: Pieces) {
        root.addChild(pieces.copy("drone"))
        root.isEnabled = false
    }

    var isMoving: Bool { place != goal || (goal != nil && presence < 1) }

    func go(to spot: Spot?, has isThere: Bool) {
        guard isThere else { return goal = nil }
        goal = spot.map { Vec($0.point, $0.deck.height + Self.high) } ?? Self.base
        turn = spot?.facing ?? 180
    }

    func step(_ seconds: Double) {
        guard isMoving else { return }
        presence = max(0, min(1, presence + (place != goal ? -1 : 1) * seconds / 0.5))
        if presence <= 0 {
            place = goal
            if let goal { root.position = goal }
            root.orientation = simd_quatf(turn: turn)
        }
        root.isEnabled = place != nil
        root.components.set(OpacityComponent(opacity: Float(presence)))
        if presence >= 1 { root.components.remove(OpacityComponent.self) }
    }
}

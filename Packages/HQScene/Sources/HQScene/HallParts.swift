import HQBuilding
import RealityKit
import simd

/// The glass doors: they slide open for whoever is near.
@MainActor final class GlassDoors {
    private struct Leaf {
        let door: Door
        let pane: Entity
        var open = 0.0
    }
    private var leaves: [Leaf] = []
    /// What isn't part of the solid building.
    private(set) var parts: Set<ObjectIdentifier> = []

    func put(_ doors: [Door], _ make: (Door) -> Entity) {
        leaves = doors.map { door in
            let pane = make(door)
            pane.scale = Vec(Float(door.wide), Float(door.high), 1)
            return Leaf(door: door, pane: pane)
        }
        parts = []
        leaves.forEach { $0.pane.each { parts.insert(ObjectIdentifier($0)) } }
    }

    /// Says whether one still moves.
    func move(_ people: [Spot], _ seconds: Double, still: Bool) -> Bool {
        var isMoving = false
        for index in leaves.indices {
            let (door, open) = (leaves[index].door, leaves[index].open)
            let goal = people.contains { door.isNear($0.point, $0.deck) } ? 1.0 : 0
            guard open != goal else { continue }
            let step = seconds / 0.45
            let next = still ? goal : goal > open ? min(goal, open + step) : max(goal, open - step)
            leaves[index].open = next
            isMoving = true
            let eased = next * next * (3 - 2 * next)
            leaves[index].pane.position = Vec(
                door.spot.offset(-door.wide * 0.94 * eased, 0.03).point, door.spot.deck.height + 0.01)
        }
        return isMoving
    }

    /// How far a door is open, 0 to 1.
    func openness(of door: Door) -> Double { leaves.first { $0.door == door }?.open ?? 0 }
}

/// Little things on the desks. Inside, the ones on far desks aren't drawn; from above everything is, as in the approved
/// picture.
@MainActor final class Trifles {
    private var things: [Entity] = []
    private var seenFrom: Vec?

    func clear() { (things, seenFrom) = ([], nil) }
    func add(_ thing: Entity) { things.append(thing) }

    func show(near eye: Vec?) {
        if let eye, let seenFrom, simd_distance(eye, seenFrom) < 1 { return }
        guard eye != seenFrom else { return }
        seenFrom = eye
        for thing in things {
            let isSeen = eye.map { simd_distance($0, thing.position(relativeTo: nil)) < 15 } ?? true
            if thing.isEnabled != isSeen { thing.isEnabled = isSeen }
        }
    }
}

/// A mesh's triangles, kept with the mesh: a freed one's identity would soon belong to another.
struct MeshShapes {
    let mesh: MeshResource
    let shapes: [([Vec], [Int])]
}

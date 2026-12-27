import HQBuilding
import RealityKit

/// An item that is switched on again comes in: carried under the roof from the garage's door or the crane, then let down on its place.
@MainActor final class Arrivals {
    private struct Load {
        let entity: Entity
        let goal: Vec
        let start: Vec
        var passed: Double
    }
    static let length = 3.6
    /// High enough to pass over the glass wall's doors and everyone's head.
    private static let high = 5.4
    private var loads: [Load] = []

    var isMoving: Bool { !loads.isEmpty }

    /// `parts`: the new things, in the order they come.
    func bring(_ parts: [(entity: Entity, byDoor: Bool)]) {
        loads.forEach { $0.entity.position = $0.goal }
        loads = parts.enumerated().map { index, part in
            let goal = part.entity.position, high = max(Float(Self.high), goal.y + 2.5)
            let start = part.byDoor ? Vec(Point(27, 1.5), Double(high)) : Vec(goal.x, high, -Float(Hall.craneHome))
            part.entity.position = start
            return Load(entity: part.entity, goal: goal, start: start, passed: -0.25 * Double(min(index, 12)))
        }
    }

    /// True when the last thing has just been put down.
    func step(_ seconds: Double) -> Bool {
        guard isMoving else { return false }
        for index in loads.indices {
            loads[index].passed += seconds
            let load = loads[index], share = min(1, max(0, load.passed / Self.length))
            let along = Self.eased(min(1, share / 0.65)), down = Self.eased(max(0, (share - 0.65) / 0.35))
            let above = Vec(load.goal.x, load.start.y, load.goal.z)
            load.entity.position = blend(blend(load.start, above, Float(along)), load.goal, Float(down))
        }
        loads.removeAll { $0.passed >= Self.length }
        return !isMoving
    }

    private static func eased(_ share: Double) -> Double { share * share * (3 - 2 * share) }
}

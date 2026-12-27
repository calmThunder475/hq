import Foundation

/// What the owner can switch off, and the second floor of desks that is one of them (owner changes 15 and 18).
extension Building {
    /// The second floor over the spare bay. Only a stair goes up, so only people have desks there.
    static let upper = "upper"
    static let upperFloor = Extra(id: upper, cell: Wing.upper)

    /// The items as the owner wants them now. Whoever loses a floor gets another desk.
    @discardableResult public mutating func setPerks(_ wanted: Set<Perk>) -> [BuildingChange] {
        let before = perks
        change(perks: wanted)
        guard before.contains(.upperFloor) != wanted.contains(.upperFloor) else { return [] }
        guard !wanted.contains(.upperFloor) else {
            change(extras: extras + [Self.upperFloor])
            return []
        }
        let moving = (seats[Self.upper] ?? []).compactMap { $0.flatMap { workers[$0] } }
        change(extras: extras.filter { $0.id != Self.upper })
        return [.removed(zone: Self.upper)] + reseat(moving)
    }

    /// Whether someone can get to a zone's desks.
    func suits(_ zone: String, _ worker: Worker) -> Bool { zone != Self.upper || worker.look == .human }

    /// The next floor without a department that suits them, in the order they fill up.
    func nextFloor(for worker: Worker) -> Int? {
        extras.firstIndex { $0.department == nil && suits($0.id, worker) }
    }

    /// Gives them other desks, one after the other.
    @discardableResult mutating func reseat(_ moving: [Worker]) -> [BuildingChange] {
        moving.forEach { leave($0.id) }
        return moving.flatMap { hire($0) }
    }
}

import Foundation

/// One of HQ's employees, as far as the building cares.
public struct Worker: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public var role: String
    public var department: Department
    public var look: Look
    public var temporary: Bool

    public init(id: String, role: String, department: Department, look: Look, temporary: Bool = false) {
        self.id = id
        self.role = Roster.key(role)
        self.department = department
        self.look = look
        self.temporary = temporary
    }

    /// Someone with a known role, with that role's default look.
    public init(role: String, id: String? = nil, look: Look? = nil, temporary: Bool = false) {
        let known = Roster[role]
        self.init(
            id: id ?? Roster.key(role), role: role, department: known?.department ?? .people,
            look: look ?? known?.look ?? .toolbot,
            temporary: temporary)
    }
}

/// How the hall grows. Settings → Building (M6) changes these.
public struct GrowthRules: Hashable, Codable, Sendable {
    public enum First: String, Codable, Sendable { case area, levels }
    public var first = First.area
    /// Times the starting length.
    public var maximumLength = 2.0
    public var daysBeforeRemoval = 7

    public init(first: First = .area, maximumLength: Double = 2, daysBeforeRemoval: Int = 7) {
        self.first = first
        self.maximumLength = maximumLength
        self.daysBeforeRemoval = daysBeforeRemoval
    }

    var maximumRows: Int { max(0, Int((maximumLength - 1) * FloorPlan.long / FloorPlan.step)) }
}

/// What the office shows while the building changes: the crane lowers desks, a bay goes up, a level appears.
public enum BuildingChange: Hashable, Sendable {
    case seated(worker: String, zone: String)
    case desksLowered(zone: String)
    case bayBuilt(row: Int)
    case levelBuilt(Deck)
    case dimmed(zone: String)
    case removed(zone: String)
    case bayRemoved(row: Int)
    case levelRemoved(Deck)
}

/// The living building: the starting hall, what it has grown, and who has which desk. Pure and saved as it is; the same
/// hires always give the same building.
public struct Building: Hashable, Codable, Sendable {
    /// A floor beyond the starting ones. Without a department it is a spare bay.
    public struct Extra: Hashable, Codable, Sendable {
        public let id: String
        public let cell: FloorPlan.Cell
        public var department: Department?
        /// Since when nobody has a desk there: its lights are off.
        public var emptySince: Date?
    }

    public static let version = 2
    public private(set) var version = Building.version
    public var rules: GrowthRules
    public private(set) var rows = 0
    public private(set) var levels: [Deck] = []
    public private(set) var extras: [Extra]
    /// Zone → who sits there, nil for a free desk.
    public private(set) var seats: [String: [String?]] = [:]
    public private(set) var workers: [String: Worker] = [:]
    /// What the owner has switched off. Only this is kept, so everything else is there, whatever saved the building.
    private var off: Set<Perk> = [] { didSet { perks = Set(Perk.allCases).subtracting(off) } }
    public private(set) var perks = Set(Perk.allCases)
    private enum CodingKeys: String, CodingKey { case version, rules, rows, levels, extras, seats, workers, off }

    public init(rules: GrowthRules = GrowthRules()) {
        self.rules = rules
        extras = [Extra(id: "spare", cell: FloorPlan.zone("spare").cell), Building.upperFloor]
        for zone in FloorPlan.zones where zone.department != nil {
            seats[zone.id] = Array(repeating: nil, count: zone.id == "hub" ? 2 : FloorPlan.seatsPerZone)
        }
    }

    public struct Desk: Hashable, Sendable {
        public let zone: String
        public let seat: Int
        public let spot: Spot
        /// How much higher than a normal desk it is: some are standing desks.
        public let raise: Double
    }

    public func desk(of worker: String) -> Desk? {
        for (zone, taken) in seats {
            if let seat = taken.firstIndex(of: worker), let cell = cell(of: zone) {
                let stands = zone != "hub" && FloorPlan.isStanding(model(of: zone), seat: seat)
                return Desk(
                    zone: zone, seat: seat, spot: FloorPlan.desk(seat, in: cell, hub: zone == "hub"),
                    raise: stands ? FloorPlan.raise : 0)
            }
        }
        return nil
    }

    public func cell(of zone: String) -> FloorPlan.Cell? {
        FloorPlan.zones.first { $0.id == zone }?.cell ?? extras.first { $0.id == zone }?.cell
    }
    public func department(of zone: String) -> Department? {
        extras.first { $0.id == zone }?.department ?? FloorPlan.zones.first { $0.id == zone }?.department
    }
    /// Which of the starting floors a zone looks like: an extra floor is furnished like its department's first.
    public func model(of zone: String) -> String {
        guard let extra = extras.first(where: { $0.id == zone }) else { return zone }
        guard let department = extra.department else { return "spare" }
        return FloorPlan.zones.first { $0.department == department && $0.id != "hub" }?.id ?? "business"
    }
    public func isDark(_ zone: String) -> Bool { extras.first { $0.id == zone }?.emptySince != nil }

    /// What stands at a desk follows the look of whoever sits there; a free desk has neither.
    public enum Fixture: Sendable { case chair, dock, none }
    public func fixture(_ zone: String, _ seat: Int) -> Fixture {
        guard let id = seats[zone]?[seat], let worker = workers[id] else { return .none }
        return worker.look == .human ? .chair : .dock
    }

    /// The zones of the starting hall that carry a department, then the grown ones, in order.
    public var staffedZones: [String] {
        FloorPlan.zones.filter { $0.department != nil }.map(\.id) + extras.filter { $0.department != nil }.map(\.id)
    }
    /// The floor that is ready for the next desks.
    public var spare: Extra? { extras.first { $0.department == nil && $0.id != Building.upper } }
    public var front: Double { FloorPlan.front(rows: rows) }

    // MARK: Saved, and changed from beside

    /// A building saved while the office had levels gets everything (owner change 18).
    public init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        version = try saved.decode(Int.self, forKey: .version)
        rules = try saved.decode(GrowthRules.self, forKey: .rules)
        rows = try saved.decode(Int.self, forKey: .rows)
        levels = try saved.decode([Deck].self, forKey: .levels)
        extras = try saved.decode([Extra].self, forKey: .extras)
        seats = try saved.decode([String: [String?]].self, forKey: .seats)
        workers = try saved.decode([String: Worker].self, forKey: .workers)
        // An item that a later version took out again is left behind.
        off = Set(try saved.decodeIfPresent([String].self, forKey: .off)?.compactMap(Perk.init) ?? [])
        perks.subtract(off)
        if !off.contains(.upperFloor), !extras.contains(where: { $0.id == Building.upper }) {
            extras.append(Building.upperFloor)
        }
    }

    mutating func change(perks wanted: Set<Perk>) { off = Set(Perk.allCases).subtracting(wanted) }
    mutating func change(extras wanted: [Extra]) {
        extras = wanted
        seats = seats.filter { zone, _ in cell(of: zone) != nil }
    }
    /// Frees someone's desk; they are still on the staff list only if they are hired again.
    mutating func leave(_ id: String) {
        workers[id] = nil
        for (zone, taken) in seats {
            if let seat = taken.firstIndex(of: id) { seats[zone]?[seat] = String?.none }
        }
    }

    // MARK: Hiring

    /// Gives someone a desk, and makes room first if there is none.
    @discardableResult public mutating func hire(_ worker: Worker) -> [BuildingChange] {
        if workers[worker.id] != nil {
            workers[worker.id] = worker
            return []
        }
        workers[worker.id] = worker
        // Their own chair in the starting hall, then any free desk of the department, a dark floor of its own included.
        for (zone, plan) in FloorPlan.seats {
            if let seat = plan.firstIndex(of: worker.id), seats[zone]?[seat] == nil { return sit(worker, zone, seat) }
        }
        let own = staffedZones.filter {
            department(of: $0) == worker.department && $0 != "hub" && suits($0, worker)
        }
        let hubSeat = worker.department == .leadership ? free(in: "hub").map { ("hub", $0) } : nil
        if let (zone, seat) = hubSeat ?? own.compactMap({ zone in free(in: zone).map { (zone, $0) } }).first {
            return sit(worker, zone, seat)
        }
        var changes: [BuildingChange] = []
        // Another department's dark floor is reused before anything new is built.
        if let dark = extras.firstIndex(where: { $0.emptySince != nil && suits($0.id, worker) }) {
            extras[dark].department = worker.department
        } else {
            if nextFloor(for: worker) == nil { changes += grow() }
            guard let index = nextFloor(for: worker) else { return changes }
            extras[index].department = worker.department
            seats[extras[index].id] = Array(repeating: nil, count: FloorPlan.seatsPerZone)
            changes.append(.desksLowered(zone: extras[index].id))
        }
        for extra in extras where extra.department == worker.department && suits(extra.id, worker) {
            if let seat = free(in: extra.id) { return changes + sit(worker, extra.id, seat) }
        }
        return changes
    }

    /// The seats a name in the starting plan belongs to stay free for that name as long as others are.
    private func free(in zone: String) -> Int? {
        guard let taken = seats[zone] else { return nil }
        let plan = FloorPlan.seats[zone]
        return taken.indices.first { taken[$0] == nil && (plan?[$0] ?? nil) == nil }
            ?? taken.indices.first { taken[$0] == nil }
    }

    private mutating func sit(_ worker: Worker, _ zone: String, _ seat: Int) -> [BuildingChange] {
        seats[zone]?[seat] = worker.id
        if let index = extras.firstIndex(where: { $0.id == zone }) { extras[index].emptySince = nil }
        return [.seated(worker: worker.id, zone: zone)]
    }

    private mutating func grow() -> [BuildingChange] {
        let longer = rows < rules.maximumRows && (rules.first == .area || !levels.isEmpty)
        if longer {
            rows += 1
            extras += FloorPlan.cells(row: rows).map { Extra(id: "bay\(rows)-\($0.column)", cell: $0) }
            return [.bayBuilt(row: rows)]
        }
        let level = Deck.level(2 + levels.count)
        levels.append(level)
        extras += FloorPlan.cells(level: level).map {
            Extra(id: "level\(level.rawValue)-\($0.column)-\($0.row)", cell: $0)
        }
        return [.levelBuilt(level)]
    }

    /// A temporary hire leaves. Their desk is free, and an empty floor goes dark.
    @discardableResult public mutating func release(_ id: String, now: Date) -> [BuildingChange] {
        guard workers.removeValue(forKey: id) != nil,
            let (zone, seat) = seats.compactMap({ zone, taken in
                taken.firstIndex(of: id).map { (zone, $0) }
            }).first
        else { return [] }
        seats[zone]?[seat] = String?.none
        guard seats[zone]?.allSatisfy({ $0 == nil }) == true, let index = extras.firstIndex(where: { $0.id == zone })
        else { return [] }
        extras[index].emptySince = now
        return [.dimmed(zone: zone)]
    }

    /// Changing a look swaps the chair for a dock, or back. Nothing else.
    public mutating func setLook(_ look: Look, for id: String) {
        workers[id]?.look = look
        // Robots can't get up to the second floor: they move to another desk.
        if let worker = workers[id], let zone = desk(of: id)?.zone, !suits(zone, worker) { reseat([worker]) }
    }

    /// Takes away floors that have been dark for a week, then the bays and levels that hold nothing. Never the starting hall.
    @discardableResult public mutating func tidy(now: Date) -> [BuildingChange] {
        var changes: [BuildingChange] = []
        let limit = TimeInterval(rules.daysBeforeRemoval) * 86_400
        for index in extras.indices {
            guard let since = extras[index].emptySince, now.timeIntervalSince(since) >= limit else { continue }
            extras[index].department = nil
            extras[index].emptySince = nil
            seats[extras[index].id] = nil
            changes.append(.removed(zone: extras[index].id))
        }
        guard !changes.isEmpty else { return [] }
        while let top = levels.last, extras.allSatisfy({ $0.cell.deck != top || $0.department == nil }) {
            extras.removeAll { $0.cell.deck == top }
            levels.removeLast()
            changes.append(.levelRemoved(top))
        }
        while rows > 0, extras.allSatisfy({ $0.cell.deck != .hall || $0.cell.row != -rows || $0.department == nil }) {
            extras.removeAll { $0.cell.deck == .hall && $0.cell.row == -rows }
            changes.append(.bayRemoved(row: rows))
            rows -= 1
        }
        return changes
    }

    /// Everything a path has to go round, and the lane as it is now.
    public var ways: Ways { Ways(self) }

    /// A building saved with an older floor plan: everyone moves into the new one, with their looks and the owner's rules.
    public func movedIn() -> Building {
        var next = Building(rules: rules)
        next.setPerks(perks)
        for worker in workers.values.sorted(by: { $0.id < $1.id }) { next.hire(worker) }
        return next
    }

    /// The starting staff: whoever has a desk in the approved plan.
    public static func opening(_ roles: [String] = Roster.all.map(\.role)) -> Building {
        var building = Building()
        for role in roles { building.hire(Worker(role: role)) }
        return building
    }
}

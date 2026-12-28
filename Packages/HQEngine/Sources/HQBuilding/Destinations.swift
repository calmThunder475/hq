import Foundation

/// A place the owner can go to by name (owner change 14).
public struct Destination: Identifiable, Hashable, Sendable {
    public enum Group: String, CaseIterable, Sendable {
        case departments = "Departments", rooms = "Rooms and places", floors = "Floors", people = "Employees"
    }
    public let id: String
    public let name: String
    public let group: Group
    /// Where the owner stands there, and what they look at.
    public let spot: Spot
    /// Whose desk it is.
    public var worker: String?

    init(_ id: String, _ name: String, _ group: Group, _ spot: Spot, worker: String? = nil) {
        (self.id, self.name, self.group, self.spot, self.worker) = (id, name, group, spot, worker)
    }
}

extension FloorPlan.Place {
    public var title: String {
        switch self {
        case .door: "Door"
        case .unpacking: "Unpacking spot"
        case .reception: "Reception"
        case .charging: "Charging dock"
        case .care: "Maintenance corner"
        case .outbox: "Outbox"
        case .lift: "Lift"
        case .library: "Library"
        case .coffee: "Coffee bar"
        case .kitchen: "Kitchen"
        case .server: "Server room"
        case .meeting: "Meeting room"
        case .huddle: "Huddle rooms"
        case .focus: "Focus booths"
        case .training: "Training room"
        case .balcony: "Your balcony"
        case .shipped: "Shipped wall"
        }
    }

    /// Where to stand to see it, and which way to look.
    var stand: Spot {
        let deck: Deck = upstairs ? .gallery : .hall
        func at(_ x: Double, _ y: Double, _ facing: Double) -> Spot { Spot(Point(x, y), facing: facing, deck: deck) }
        return switch self {
        case .door: at(-17.6, 2.75, 90)
        case .unpacking: at(-15.7, 9.6, 50)
        case .reception: at(-9.4, 2.8, -90)
        case .charging: at(center.x - 1.6, box.far + 1.3, 160)
        case .care: at(center.x, box.near - 0.7, 0)
        case .outbox: at(-16.6, 6.9, 90)
        case .lift: at(center.x, box.near - 1.6, 0)
        case .library: at(-8, 54.4, 0)
        case .coffee: at(17.0, 53.4, 0)
        case .kitchen: at(-14.9, 17.4, 60)
        case .server: at(-17.0, 35, 60)
        case .meeting: at(-2.1, 57.4, 70)
        case .huddle: at((FloorPlan.huddles[0].left + FloorPlan.huddles[0].right) / 2, 57.85, 0)
        case .focus: at(-17.7, 29.4, 0)
        case .training: at(-15.75, 21.6, 40)
        case .balcony: at(-15.1, 16.9, -100)
        case .shipped: at(7.1, 58.4, 0)
        }
    }
}

extension Building {
    /// Every place by name, the way the owner would walk past them: each department and who works there, the rooms, the
    /// floors.
    public func destinations(names: [String: String] = [:]) -> [Destination] {
        var out: [Destination] = [], used: Set<String> = []
        for zone in FloorPlan.zones.map(\.id) + extras.map(\.id).filter({ $0 != "spare" }) {
            guard let cell = cell(of: zone) else { continue }
            out.append(
                Destination("zone-" + zone, title(of: zone), .departments, stand(before: cell, hub: zone == "hub")))
            for worker in (seats[zone] ?? []).compactMap({ $0.flatMap { workers[$0] } }) {
                guard let desk = desk(of: worker.id) else { continue }
                let given = names[worker.id] ?? Roster[worker.role]?.label ?? worker.role
                var name = given, number = 2
                while !used.insert(name).inserted { (name, number) = ("\(given) \(number)", number + 1) }
                out.append(
                    Destination(
                        "worker-" + worker.id, name, .people, FloorPlan.beside(desk.spot), worker: worker.id))
            }
        }
        out += FloorPlan.Place.allCases.map { Destination($0.rawValue, $0.title, .rooms, $0.stand) }
        out += FloorPlan.phoneBooths.prefix(1).map {
            Destination("phones", "Phone booths", .rooms, $0.offset(0.8, -1.4, turn: 30))
        }
        out += [
            Destination("floor-0", "Ground floor", .floors, FloorPlan.welcome),
            Destination("floor-1", "Left mezzanine", .floors, Spot(Point(-14.7, 23.8), facing: -60, deck: .gallery)),
            Destination("floor-1b", "Back mezzanine", .floors, Spot(Point(11.4, 56.2), facing: 160, deck: .gallery)),
        ]
        out += wingPlaces
        out += levels.map {
            Destination(
                "floor-\($0.rawValue)", "Floor \($0.rawValue)", .floors, Spot(Point(0.5, 51.2), facing: 180, deck: $0))
        }
        return out
    }

    /// At the edge of a floor, looking over it.
    private func stand(before cell: FloorPlan.Cell, hub: Bool) -> Spot {
        if cell == Wing.upper { return Spot(Wing.landing.center, facing: -30, deck: .gallery) }
        // The second floor's stair runs along the front of the bay below it.
        if perks.contains(.upperFloor), cell == FloorPlan.Cell(2, 0) {
            return Spot(cell.center + Point(-FloorPlan.radius - 0.3, 0), facing: -90)
        }
        return Spot(cell.center + Point(0, hub ? -FloorPlan.platform.deep - 0.7 : -FloorPlan.radius), deck: cell.deck)
    }

    /// The one name a zone carries, on its badge: a line, and for Engineering's halves what they do.
    public func badgeName(_ zone: String) -> String {
        if let place = FloorPlan.Place(rawValue: zone) { return Self.short[place] ?? place.title }
        if let part = Wing.Zone(rawValue: zone) { return part.title }
        // Engineering has two teams, and each says which one it is; its further floors count with the first.
        if zone == "quality" { return title(of: zone) }
        if let department = department(of: zone) {
            return department == .engineering ? title(of: "build") : department.title
        }
        return FloorPlan.zones.first { $0.id == zone }?.name.first ?? title(of: zone)
    }
    private static let short: [FloorPlan.Place: String] = [.charging: "Charging", .care: "Maintenance"]

    /// "Engineering: build and DevOps".
    public func title(of zone: String) -> String {
        if let known = FloorPlan.zones.first(where: { $0.id == zone }),
            extras.first(where: { $0.id == zone })?.department == nil
        {
            return known.name.joined(separator: ": ")
        }
        guard let extra = extras.first(where: { $0.id == zone }) else { return zone }
        if zone == Self.upper { return "\(extra.department?.title ?? "Free desks"), second floor" }
        let place = extra.cell.deck == .hall ? "row \(-extra.cell.row)" : "floor \(extra.cell.deck.rawValue)"
        let side = ["left", "middle", "right"][extra.cell.column]
        return "\(extra.department?.title ?? "Spare bay"), \(place) \(side)"
            + (extra.cell.deck == .hall ? "" : " \(extra.cell.row + 1)")
    }

    /// Which zone or room a point is in, or the nearest one.
    public func place(at point: Point, _ deck: Deck) -> (name: String, isInside: Bool) {
        var best: (name: String, far: Double)?
        func consider(_ name: String, _ far: Double) { if far < best?.far ?? .infinity { best = (name, far) } }
        for zone in FloorPlan.zones.map(\.id) + extras.map(\.id) {
            guard let cell = cell(of: zone), cell.deck == deck else { continue }
            consider(title(of: zone), max(0, point.distance(to: cell.center) - FloorPlan.radius))
        }
        for place in FloorPlan.Place.allCases where (place.upstairs ? Deck.gallery : .hall) == deck {
            let box = place.box
            let across = max(box.left - point.x, 0, point.x - box.right)
            consider(place.title, hypot(across, max(box.near - point.y, 0, point.y - box.far)))
        }
        considerWing(point, deck, consider)
        guard let best else { return ("Floor \(deck.rawValue)", true) }
        return (best.name, best.far <= 0)
    }

    public static func title(of deck: Deck) -> String {
        deck == .hall
            ? "ground floor" : deck == .gallery ? "mezzanine" : deck == .roof ? "roof" : "floor \(deck.rawValue)"
    }

    /// The glass room or booth a point is in, and its door.
    public func room(at point: Point, _ deck: Deck) -> Door? {
        doors.first { door in
            guard door.spot.deck == deck else { return false }
            let local = (point - door.spot.point).turned(-door.spot.facing)
            guard local.y > 0 else { return false }
            if door.wide < 1 { return local.y < 0.9 && abs(local.x) < FloorPlan.booth.wide }
            let boxes =
                [FloorPlan.Place.meeting, .training, .server].map(\.box) + FloorPlan.huddles
                + [Wing.podcast] + Wing.things.filter { $0.id == "karaoke" }.map(\.box)
            return boxes.contains { $0.holds(point) && $0.holds(door.spot.point) }
        }
    }
}

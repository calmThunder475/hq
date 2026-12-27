import Foundation

/// Where everything stands: the layout the owner approved in round 4 with the room of owner change 12, number for number
/// the same as `Art/blender/warehouse/floorplan.py`, which the pictures are drawn from. A hall that has grown adds rows of
/// floors at the entrance end; the starting plan never moves.
public enum FloorPlan {
    public static let radius = 4.6, gap = 3.0
    public static let step = radius * 3.0.squareRoot() + gap
    /// The window rhythm: eight bays.
    public static let bay = 6.8
    public static let west = -19.6, east = 20.1, long = bay * 8
    /// The gallery's inner edges, where its left side begins, and its height.
    public static let edge = -14.05, back = 48.6, galleryStart = 14.2, deck = 4.3
    public static let columns = [-5.7, -5.7 + step * 3.0.squareRoot() / 2, -5.7 + step * 3.0.squareRoot()]
    public static let first = 8.3
    public static let hubRadius = radius + 0.42, hubHeight = 0.12
    /// Half the width and depth of a floor's rug and of the hub's wood platform, and how round their corners are.
    static let rug = Soft(wide: 3.66, deep: 3.2, round: 2.2), platform = Soft(wide: 4.3, deep: 3.5, round: 3.0)
    /// The robots' lane, a main walkway, the last steps to a floor, and the least between two floors.
    public static let lane = 1.2, walk = 3.0, path = 1.6, pass = 2.4
    /// Clear behind every chair and dock.
    public static let behind = 1.2
    /// Floors lie this much above the concrete.
    public static let flat = 0.008

    public struct Cell: Hashable, Codable, Sendable {
        public var column: Int
        public var row: Int
        public var deck: Deck
        public init(_ column: Int, _ row: Int, deck: Deck = .hall) {
            self.column = column
            self.row = row
            self.deck = deck
        }
        public var center: Point {
            Point(FloorPlan.columns[column], FloorPlan.first + FloorPlan.step * (Double(row) + (column == 1 ? 0.5 : 0)))
        }
    }

    public struct Zone: Hashable, Sendable {
        public let id: String
        public let cell: Cell
        public let department: Department?
        /// The one name it carries: a line, and a smaller second one.
        public let name: [String]
    }

    public static let zones: [Zone] = [
        Zone(id: "people", cell: Cell(0, 0), department: .people, name: ["People & admin"]),
        Zone(id: "product", cell: Cell(0, 1), department: .product, name: ["Product"]),
        Zone(id: "build", cell: Cell(0, 2), department: .engineering, name: ["Engineering", "build and DevOps"]),
        Zone(id: "quality", cell: Cell(0, 3), department: .engineering, name: ["Engineering", "quality and security"]),
        Zone(id: "design", cell: Cell(1, 0), department: .design, name: ["Design"]),
        Zone(id: "hub", cell: Cell(1, 1), department: .leadership, name: ["Leadership"]),
        Zone(id: "lounge", cell: Cell(1, 2), department: nil, name: ["Lounge"]),
        Zone(id: "spare", cell: Cell(2, 0), department: nil, name: ["Spare bay"]),
        Zone(id: "data", cell: Cell(2, 1), department: .data, name: ["Data"]),
        Zone(id: "business", cell: Cell(2, 2), department: .business, name: ["Business"]),
        Zone(id: "marketing", cell: Cell(2, 3), department: .marketing, name: ["Marketing & sales"]),
    ]
    /// One of the starting zones, by its id; the hub for an id that doesn't exist.
    public static func zone(_ id: String) -> Zone { zones.first { $0.id == id } ?? zones[5] }

    /// The corner nearest the door, and the one furthest from it.
    public struct Box: Hashable, Sendable {
        public let left: Double
        public let near: Double
        public let right: Double
        public let far: Double
        var outline: [Point] { [Point(left, near), Point(right, near), Point(right, far), Point(left, far)] }
        public var center: Point { Point((left + right) / 2, (near + far) / 2) }
        func holds(_ point: Point) -> Bool {
            point.x >= left - 0.01 && point.x <= right + 0.01 && point.y >= near - 0.01 && point.y <= far + 0.01
        }
    }

    public enum Place: String, CaseIterable, Sendable {
        case door, unpacking, charging, care, outbox, lift, library, coffee, kitchen, server, meeting, huddle, focus,
            training, balcony, shipped

        public var upstairs: Bool { [.meeting, .huddle, .focus, .training, .balcony, .shipped].contains(self) }

        public var box: Box {
            func made(_ left: Double, _ near: Double, _ right: Double, _ far: Double) -> Box {
                Box(left: left, near: near, right: right, far: far)
            }
            return switch self {
            case .door: made(west, 1.2, west + 0.4, 4.3)
            case .unpacking: made(-19.2, 10.0, -16.4, 12.6)
            case .charging: made(columns[1] - 4.5, 1.5, columns[1] + 4.5, 4.2)
            case .care: made(9.6, 1.5, 11.8, 3.2)
            case .outbox: made(-19.2, 4.7, -18.65, 8.3)
            case .lift: made(-3.6, 46.35, -1.4, 48.55)
            case .library: made(-12.2, 48.7, -5.8, 51.4)
            case .coffee: made(9.3, 48.2, 15.3, 51.7)
            case .kitchen: made(-19.4, 15.9, -16.2, 21.9)
            case .server: made(-19.3, 30.0, -16.0, 36.0)
            case .meeting: made(-13.4, 49.7, -3.0, 54.0)
            case .huddle: made(8.4, 50.6, 14.4, 54.0)
            case .focus: made(-19.2, 30.2, -16.2, 31.6)
            case .training: made(-19.1, 20.4, -15.25, 27.2)
            case .balcony: made(-19.1, 14.8, -14.3, 19.0)
            case .shipped: made(0, 54.2, 7.6, 54.4)
            }
        }
        public var center: Point { Point((box.left + box.right) / 2, (box.near + box.far) / 2) }
        public var outline: [Point] {
            [
                Point(box.left, box.near), Point(box.right, box.near), Point(box.right, box.far),
                Point(box.left, box.far),
            ]
        }
    }

    public static let clock = Point(columns[1], long)
    public static let nextHire = Cell(2, 0).center + Point(-2.6, 2.8)
    public static let stair = Point(Cell(1, 2).center.x, 45.0)
    static let stairFoot = 320.0, stairHead = 90.0, stairOut = 3.4, stairMiddle = 2.575, stairInner = 2.05

    public static func corners(of cell: Cell, radius across: Double = radius) -> [Point] {
        (0..<6).map { cell.center + Point.at(Double($0) * 60, across) }
    }
    /// A rectangle with round corners.
    struct Soft: Sendable {
        let wide: Double, deep: Double, round: Double
        func outline(around middle: Point) -> [Point] {
            [Point(1, 1), Point(-1, 1), Point(-1, -1), Point(1, -1)].enumerated().flatMap { quarter, side in
                (0...8).map { step in
                    middle + Point(side.x * (wide - round), side.y * (deep - round))
                        + Point.at(90 * (Double(quarter) + Double(step) / 8), round)
                }
            }
        }
    }
    /// What lies on a zone's floor: a rug, or the hub's wood platform. It stays inside the zone's share of the hall.
    public static func rug(of cell: Cell, isHub: Bool = false) -> [Point] {
        (isHub ? platform : rug).outline(around: cell.center)
    }
    /// A zone's share of the hall: the distances between zones are kept from here.
    public static func outline(_ zone: Zone) -> [Point] {
        corners(of: zone.cell, radius: zone.id == "hub" ? hubRadius : radius)
    }

    /// A zone's badge: over empty floor, never over someone at their desk or over a neighbour.
    public static func badge(_ zone: String, in cell: Cell) -> Point {
        let known: [String: Point] = ["hub": Point(-3.0, -2.0), "design": Point(6.6, -3.0), "people": Point(5.2, -1.7)]
        return cell.center + (known[zone] ?? (cell.column == 2 ? Point(5.8, -2.6) : Point(-5.0, 2.8)))
    }

    /// Where the name of a zone without desks is: in front of it, over empty floor.
    public static func nameplate(_ place: String) -> Point {
        switch place {
        case "lounge": Cell(1, 2).center + Point(0, -3.5)
        case "spare": Cell(2, 0).center + Point(0, -1.2)
        case _ where Wing.Zone(rawValue: place) != nil: Wing.Zone(rawValue: place)?.name ?? hub
        case "charging": Place.charging.center + Point(-2.4, -2.1)
        case "unpacking": Place.unpacking.center + Point(0.2, 2.2)
        default: Place.care.center + Point(0.2, -1.6)
        }
    }

    // MARK: Growth

    /// The floors one more row adds at the entrance end. The first new row leaves the middle to the charging dock.
    public static func cells(row: Int) -> [Cell] {
        row == 1 ? [Cell(0, -1), Cell(2, -1)] : [Cell(0, -row), Cell(1, -row), Cell(2, -row)]
    }
    /// A whole extra level: the hall's grid without the middle column's far end, where the stair and lift come up.
    public static func cells(level: Deck) -> [Cell] {
        (0..<4).flatMap { row in
            [Cell(0, row, deck: level), Cell(2, row, deck: level)] + (row < 3 ? [Cell(1, row, deck: level)] : [])
        }
    }
    /// The hall's front wall after growing.
    public static func front(rows: Int) -> Double { -Double(rows) * step }

    // MARK: Ways

    static let hub = Cell(1, 1).center
    static func around(_ radius: Double, _ turn: Double) -> Point { hub + Point.at(turn, radius) }

    /// Curves of radius `r` instead of corners: wheels don't turn on the spot.
    static func rounded(_ line: [Point], _ across: Double) -> [Point] {
        let loop = line.first == line.last, points = loop ? Array(line.dropLast()) : line, pieces = points.count
        var out = loop ? [] : [points[0]]
        for index in (loop ? 0 : 1)..<(loop ? pieces : pieces - 1) {
            let begin = points[(index + pieces - 1) % pieces], finish = points[index],
                third = points[(index + 1) % pieces]
            let inward = (begin - finish) * (1 / (begin - finish).length),
                outward = (third - finish) * (1 / (third - finish).length)
            let half = acos(max(-1, min(1, inward.x * outward.x + inward.y * outward.y))) / 2
            guard half < .pi / 2 - 1e-6 else { out.append(finish); continue }
            let cut = min(across / tan(half), (begin - finish).length * 0.499, (third - finish).length * 0.499)
            let entry = finish + inward * cut, local = finish + outward * cut, between = inward + outward
            let hinge = finish + between * (cut / cos(half) / between.length)
            let start = atan2(entry.y - hinge.y, entry.x - hinge.x)
            let sweep = remainder(atan2(local.y - hinge.y, local.x - hinge.x) - start, 2 * .pi)
            let far = hinge.distance(to: entry)
            out += (0...12).map {
                hinge + Point(cos(start + sweep * Double($0) / 12), sin(start + sweep * Double($0) / 12)) * far
            }
        }
        return out + [loop ? out[0] : points[pieces - 1]]
    }

    /// Where the gaps between three floors meet: the lane runs from one such corner to the next, in the middle of the gaps.
    static func corner(_ cell: Cell, _ turn: Double) -> Point { cell.center + Point.at(turn, step / 3.0.squareRoot()) }
    private static func round(_ cell: Cell, _ turns: [Double]) -> [Point] { turns.map { corner(cell, $0) } }
    private static let design = Cell(1, 0), lounge = Cell(1, 2), centre = Cell(1, 1)
    /// The middle of the gap between the first two rows of floors.
    private static let low = Cell(1, 0).center.y

    /// The robots' lane, as middle lines. The first is the loop round the hub.
    public static let lanes: [[Point]] = [
        rounded(round(centre, [0, 60, 120, 180, 240, 300]) + [corner(centre, 0)], 0.9),
        // Engineering, the lounge, the lift.
        rounded(
            [corner(centre, 120), corner(lounge, 180), corner(lounge, 120), Point(-2.3, 45.4), Point(-2.5, 46.2)], 1.2),
        // Marketing and sales.
        [corner(centre, 60), corner(lounge, 0)],
        // Round Design, past the dock and the spare bay.
        rounded(round(design, [120, 180, 240, 300, 0, 60]), 2.0),
        // People and admin, the unpacking spot, the outbox.
        rounded(
            [
                Point(corner(design, 180).x + 0.2, low), Point(-8.9, low), Point(-9.9, 12.2), Point(-15.2, 12.2),
                Point(-15.2, 9.15), Point(-17.9, 9.15),
            ], 1.0),
        // Into the dock.
        [Point(columns[1], low - step / 2), Point(columns[1], 4.8)],
    ]

    /// New rows get a branch on each side: past the door on the left, along the east wall on the right.
    public static func lanes(rows: Int) -> [[Point]] {
        guard rows > 0 else { return lanes }
        let end = Cell(0, -rows).center.y
        let left = [Point(-15.2, 9.6), Point(-15.2, -0.4), Point(-11.8, -0.4), Point(-11.8, end)]
        let right = [corner(design, 0), Point(19.1, low), Point(19.1, end)]
        return lanes + [rounded(left, 1.0), rounded(right, 1.0)]
    }

    private static let street = edge + 1.9, end = -4.2
    /// The main walkways, 3 m wide: from the door along the gallery to the Library, and to the dock, the hub and the lounge.
    public static let walks: [[Point]] = [
        [Point(west + 0.1, 2.8), Point(street, 2.8), Point(street, back - 0.1)],
        [Point(street, 2.8), Point(columns[1] - 6.2, 2.8)],
        [Point(street, hub.y), Point(end, hub.y)],
        [Point(street, hub.y + step), Point(end, hub.y + step)],
    ]
    /// The last steps to a floor, the way towards the east windows, and from the lounge past the stair to the coffee bar.
    public static let paths: [[Point]] = [
        [Point(end, hub.y), Point(hub.x - platform.wide, hub.y)],
        [Point(end, hub.y + step), Point(hub.x - radius, hub.y + step)],
        [Point(hub.x + platform.wide, hub.y), Point(east - 0.6, hub.y)],
        [Point(5.9, 39.8), Point(7.6, 41.7), Point(9.0, 45.2), Point(9.0, 48.2)],
    ]

    public struct Crossing: Hashable, Sendable {
        public let point: Point
        /// The way people walk over it, in degrees, and how wide that way is.
        public let way: Double
        public let wide: Double
    }

    /// Every place where people cross the lane. Robots give way there.
    public static func crossings(rows: Int = 0) -> [Crossing] {
        var found: [Crossing] = []
        for (walk, wide) in walks.map({ ($0, walk) }) + paths.map({ ($0, path) }) {
            for (begin, finish) in zip(walk, walk.dropFirst()) {
                for lane in lanes(rows: rows) {
                    for (third, fourth) in zip(lane, lane.dropFirst()) {
                        guard let spot = Shape.meet(begin, finish, third, fourth),
                            found.allSatisfy({ $0.point.distance(to: spot) > 0.3 })
                        else { continue }
                        found.append(
                            Crossing(
                                point: spot, way: atan2(finish.y - begin.y, finish.x - begin.x) * 180 / .pi, wide: wide)
                        )
                    }
                }
            }
        }
        return found
    }
}

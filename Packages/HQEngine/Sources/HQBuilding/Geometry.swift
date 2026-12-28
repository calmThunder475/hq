import Foundation

/// A place on a floor, in metres: x runs across the hall, y from the entrance to the far wall.
public struct Point: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static func + (begin: Point, finish: Point) -> Point { Point(begin.x + finish.x, begin.y + finish.y) }
    public static func - (begin: Point, finish: Point) -> Point { Point(begin.x - finish.x, begin.y - finish.y) }
    public static func * (begin: Point, part: Double) -> Point { Point(begin.x * part, begin.y * part) }

    public var length: Double { hypot(x, y) }
    public func distance(to other: Point) -> Double { (self - other).length }
    public func toward(_ other: Point, _ share: Double) -> Point { self + (other - self) * share }

    /// Turned around the origin, counterclockwise.
    public func turned(_ degrees: Double) -> Point {
        let begin = degrees * .pi / 180
        return Point(x * cos(begin) - y * sin(begin), x * sin(begin) + y * cos(begin))
    }

    public static func at(_ degrees: Double, _ radius: Double) -> Point { Point(radius, 0).turned(degrees) }
}

/// The floors a figure can be on. Extra levels start at `rawValue` 2.
public struct Deck: RawRepresentable, Hashable, Codable, Sendable, Comparable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let hall = Deck(rawValue: 0)
    public static let gallery = Deck(rawValue: 1)
    /// The roof terrace. Not one of the levels: nobody has a desk there.
    public static let roof = Deck(rawValue: 100)
    public static func level(_ number: Int) -> Deck { Deck(rawValue: number) }
    public static func < (begin: Deck, finish: Deck) -> Bool { begin.rawValue < finish.rawValue }

    /// Metres above the hall's floor.
    public var height: Double {
        self == .hall
            ? 0 : self == .gallery ? FloorPlan.deck : self == .roof ? 17.3 : FloorPlan.storey * Double(rawValue - 1)
    }
}

/// Where someone stands or sits: a place, and the way they face (0 looks at the far wall, counterclockwise).
public struct Spot: Hashable, Codable, Sendable {
    public var deck: Deck
    public var point: Point
    public var facing: Double

    public init(_ point: Point, facing: Double = 0, deck: Deck = .hall) {
        self.deck = deck
        self.point = point
        self.facing = facing
    }

    /// A place given from this spot's own point of view.
    public func offset(_ x: Double, _ y: Double, turn: Double = 0) -> Spot {
        Spot(point + Point(x, y).turned(facing), facing: facing + turn, deck: deck)
    }
}

/// Something that can't be walked through.
public enum Shape: Hashable, Sendable {
    case circle(Point, Double)
    case box(Point, Double, Double, turn: Double)  // centre, half width, half depth
    case polygon([Point])

    /// Whether the point is in the shape, or closer to it than `margin`.
    public func covers(_ spot: Point, margin: Double = 0) -> Bool {
        switch self {
        case .circle(let third, let across): return third.distance(to: spot) < across + margin
        case .box(let third, let between, let fourth, let turn):
            let local = (spot - third).turned(-turn)
            return hypot(max(abs(local.x) - between, 0), max(abs(local.y) - fourth, 0)) < max(margin, 1e-9)
        case .polygon(let corners):
            if Shape.inside(spot, corners) { return true }
            return margin > 0 && Shape.edges(corners).contains { Shape.distance(spot, $0, $1) < margin }
        }
    }

    public static func edges(_ corners: [Point]) -> [(Point, Point)] {
        Array(zip(corners, corners[1...] + corners[..<1]))
    }

    public static func inside(_ spot: Point, _ corners: [Point]) -> Bool {
        edges(corners).allSatisfy { begin, finish in
            (finish.x - begin.x) * (spot.y - begin.y) - (finish.y - begin.y) * (spot.x - begin.x) >= 0
        }
    }

    /// From a point to a straight piece.
    public static func distance(_ spot: Point, _ begin: Point, _ finish: Point) -> Double {
        let way = finish - begin, long = way.x * way.x + way.y * way.y
        guard long > 0 else { return spot.distance(to: begin) }
        let portion = max(0, min(1, ((spot.x - begin.x) * way.x + (spot.y - begin.y) * way.y) / long))
        return spot.distance(to: begin + way * portion)
    }

    /// Where two straight pieces cross.
    public static func meet(_ spot: Point, _ local: Point, _ across: Point, _ second: Point) -> Point? {
        let begin = local - spot, finish = second - across, part = begin.x * finish.y - begin.y * finish.x
        guard abs(part) > 1e-9 else { return nil }
        let portion = ((across.x - spot.x) * finish.y - (across.y - spot.y) * finish.x) / part,
            inward = ((across.x - spot.x) * begin.y - (across.y - spot.y) * begin.x) / part
        let ok = -1e-6...(1 + 1e-6)
        return ok.contains(portion) && ok.contains(inward) ? spot + begin * portion : nil
    }

    static func distance(_ begin: Point, _ finish: Point, _ third: Point, _ fourth: Point) -> Double {
        meet(begin, finish, third, fourth) != nil
            ? 0
            : min(
                distance(begin, third, fourth), distance(finish, third, fourth), distance(third, begin, finish),
                distance(fourth, begin, finish))
    }

    /// The clear way between two outlines.
    public static func gap(_ one: [Point], _ two: [Point]) -> Double {
        if one.contains(where: { inside($0, two) }) || two.contains(where: { inside($0, one) }) { return 0 }
        return edges(one).flatMap { side in edges(two).map { distance(side.0, side.1, $0.0, $0.1) } }.min() ?? .infinity
    }

    /// From a line's middle to an outline; 0 if it enters it.
    public static func gap(line: [Point], to shape: [Point]) -> Double {
        if line.contains(where: { inside($0, shape) }) { return 0 }
        return zip(line, line.dropFirst())
            .flatMap { begin, finish in edges(shape).map { distance(begin, finish, $0.0, $0.1) } }.min() ?? .infinity
    }
}

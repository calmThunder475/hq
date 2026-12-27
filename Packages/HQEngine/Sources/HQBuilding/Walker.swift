import Foundation

/// The owner on foot (owner change 14): where they stand, on which floor, on the stair or in the lift. They slide along
/// what is in their way and never end up in it.
public struct Walker: Hashable, Sendable {
    public enum Footing: Hashable, Sendable {
        case floor(Deck)
        /// How far up the spiral, 0 to 1.
        case stair(Double)
        /// The same on a straight stair, to the wing's mezzanine or the second floor.
        case flight(Ways.Island, Double)
    }

    /// Half a person's width, and how close they come to someone else.
    public static let room = 0.24, apart = 0.5

    public private(set) var point: Point
    public private(set) var footing: Footing

    public init(_ spot: Spot) { (point, footing) = (spot.point, .floor(spot.deck)) }

    public var height: Double {
        switch footing {
        case .floor(let deck): deck.height + Ways.rise(point, deck)
        case .stair(let share), .flight(_, let share): FloorPlan.deck * share
        }
    }
    public var deck: Deck {
        switch footing {
        case .floor(let deck): deck
        case .stair(let share), .flight(_, let share): share < 0.5 ? .hall : .gallery
        }
    }
    /// On the lift's platform.
    public var isInLift: Bool {
        guard case .floor(let deck) = footing else { return false }
        let local = point - Wing.shaft(deck)
        return abs(local.x) < 0.95 && abs(local.y) < 0.95
    }

    /// What a step depends on besides the building: everyone near, and where the lift's platform is.
    public struct Around: Sendable {
        public var others: [Point]
        public var lift: Double
        public init(others: [Point] = [], lift: Double = 0) { (self.others, self.lift) = (others, lift) }
    }

    /// A few steps in one direction. What is in the way turns them along it.
    public mutating func move(_ way: Point, _ ways: Ways, _ around: Around = Around()) {
        var left = way.length
        guard left > 1e-6 else { return }
        let ahead = way * (1 / left)
        while left > 1e-6 {
            let long = min(left, 0.1)
            left -= long
            let here = self
            let options = Self.turns.lazy.compactMap { turn in
                here.stepped(ahead.turned(turn) * (long * cos(turn * .pi / 180)), ways, around)
            }
            guard let next = options.first else { return }
            self = next
        }
    }
    private static let turns = [0.0, 20, -20, 40, -40, 60, -60, 80, -80]

    private func stepped(_ way: Point, _ ways: Ways, _ around: Around) -> Walker? {
        var next = self
        next.point = point + way
        guard let footing = ways.footing(at: next.point, from: footing) else { return nil }
        next.footing = footing
        // The platform has to be there to step on.
        if next.isInLift, abs(around.lift - next.deck.height) > 0.05 { return nil }
        for other in around.others {
            let far = next.point.distance(to: other)
            if far < Self.apart, far < point.distance(to: other) { return nil }
        }
        return next
    }

    mutating func shift(to point: Point) { self.point = point }

    /// The lift has brought them to another floor.
    public mutating func ride(to deck: Deck) {
        guard isInLift else { return }
        point = point - Wing.shaft(self.deck) + Wing.shaft(deck)
        footing = .floor(deck)
    }
}

extension Ways {
    /// Free floor for someone on foot.
    public func isFree(_ point: Point, _ deck: Deck, room: Double = Walker.room) -> Bool {
        let inside: Bool
        switch deck {
        case .hall: inside = Ways.onGround(point, front: front, room)
        case .gallery: inside = Ways.isUpstairs(point, room, perks)
        case .roof: inside = perks.contains(.terrace) && Ways.onTerrace(point, room)
        default: inside = Ways.indoors(point, front: 0, room)
        }
        return inside && solids[deck]?.contains { $0.covers(point, margin: room) } != true
    }

    /// Where a step onto this point leads, or nil when something is in the way.
    func footing(at point: Point, from now: Walker.Footing) -> Walker.Footing? {
        let step = Tread(at: point)
        switch now {
        case .stair: return step.isOn ? step.next : nil
        case .flight(let island, _): return flight(at: point, island)
        case .floor(let deck):
            if let next = step.up(from: deck) { return next }
            if let next = ontoFlight(point, deck) { return next }
            return isFree(point, deck) ? now : nil
        }
    }

    /// On a straight stair: further up or down it, or off it at an end.
    private func flight(at point: Point, _ island: Island) -> Walker.Footing? {
        guard let stair = Ways.flight(island), let share = stair.share(of: point, room: Walker.room) else { return nil }
        return share < 0 ? .floor(.hall) : share > 1 ? .floor(.gallery) : .flight(island, share)
    }

    /// From a floor to a straight stair's first or last step; the strip before it is part of the stair.
    private func ontoFlight(_ point: Point, _ deck: Deck) -> Walker.Footing? {
        guard deck <= .gallery else { return nil }
        for island in perks.contains(.upperFloor) ? [Island.wing, .upper] : [.wing] {
            guard let stair = Ways.flight(island), let share = stair.share(of: point, room: Walker.room) else {
                continue
            }
            let far = (deck == .hall ? share : 1 - share) * stair.length
            if far > -0.35, far < 0 { return .floor(deck) }
            if far >= 0, far < 0.4 { return .flight(island, share) }
        }
        return nil
    }

    /// A point on the spiral stair.
    private struct Tread {
        let isOn: Bool
        /// Before the first step, inside the circle that keeps everyone else off the stair.
        let isAtFoot: Bool
        let angle: Double
        var share: Double { (FloorPlan.stairFoot - angle) / (FloorPlan.stairFoot - FloorPlan.stairHead) }

        init(at point: Point) {
            let local = point - FloorPlan.stair, far = local.length
            let turn = atan2(local.y, local.x) * 180 / .pi
            angle = turn < 0 ? turn + 360 : turn
            isOn = far > FloorPlan.stairInner && far < FloorPlan.stairOut - 0.28
            isAtFoot =
                far > FloorPlan.stairInner && far < FloorPlan.stairOut + 0.4 && angle > FloorPlan.stairFoot
                && angle < 352
        }

        /// Where someone already on the stair comes to.
        var next: Walker.Footing? {
            if share < 0 { return angle < 352 ? .floor(.hall) : nil }
            if share > 1 { return angle > 78 ? .floor(.gallery) : nil }
            return .stair(share)
        }

        func up(from deck: Deck) -> Walker.Footing? {
            if deck == .hall, isAtFoot { return .floor(.hall) }
            guard isOn else { return nil }
            if deck == .hall, share >= 0, share < 0.08 { return .stair(share) }
            guard deck == .gallery else { return nil }
            if angle > 78, angle <= FloorPlan.stairHead { return .floor(.gallery) }
            return share <= 1 && share > 0.92 ? .stair(share) : nil
        }
    }

    /// The free place nearest to a point of a floor.
    public func nearestFree(_ point: Point, _ deck: Deck) -> Point? {
        if isFree(point, deck) { return point }
        for ring in 1...40 {
            for turn in stride(from: 0.0, to: 360, by: 15) {
                let place = point + Point.at(turn, Double(ring) * 0.15)
                if isFree(place, deck) { return place }
            }
        }
        return nil
    }
}

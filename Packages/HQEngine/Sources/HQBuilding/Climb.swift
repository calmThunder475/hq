import Foundation

/// The way over the spiral stair for the owner on foot (owner change 16): walking into the stair anywhere leads round to
/// its foot, or to its head on the mezzanine, and onto it. On the steps no aim is needed.
public struct Climb: Hashable, Sendable {
    /// The places still to come.
    public private(set) var ahead: [Point]
    public let goesUp: Bool

    /// Moves the walker along by so many metres. Says whether they got anywhere; what stands in the way still counts.
    public mutating func move(_ walker: inout Walker, _ far: Double, _ ways: Ways, _ around: Walker.Around) -> Bool {
        var left = far
        let begin = walker
        while left > 1e-4, let next = ahead.first {
            let way = next - walker.point, long = way.length
            guard long > 0.06 else {
                ahead.removeFirst()
                continue
            }
            let step = min(left, long, 0.1), before = walker.point
            walker.move(way * (step / long), ways, around)
            // Another step of the same length wouldn't get there either.
            if walker.point.distance(to: before) < step * 0.1 { break }
            left -= step
        }
        return walker != begin
    }

    /// Which way it goes on from a point.
    public func way(from point: Point) -> Point? {
        guard let next = ahead.first(where: { $0.distance(to: point) > 0.06 }) else { return nil }
        let way = next - point
        return way * (1 / way.length)
    }
}

extension Ways {
    /// Over the stair from where someone is, or nil where there is no way to it.
    public func climb(from walker: Walker, up goesUp: Bool) -> Climb? {
        let steps = Ways.spiral.map(\.point), foot = [Ways.stairFoot, FloorPlan.stair + .at(332, 2.7)]
        let whole = foot + steps + [Ways.stairTop]
        switch walker.footing {
        case .floor(let deck):
            guard deck == (goesUp ? .hall : .gallery) else { return nil }
            let points = goesUp ? whole : whole.reversed()
            guard let near = route(from: Spot(walker.point, deck: deck), to: Spot(points[0], deck: deck), .human),
                near.length < 14
            else { return nil }
            return Climb(ahead: near.steps.dropFirst().map(\.point) + points.dropFirst(), goesUp: goesUp)
        case .stair(let share):
            let here = share * Double(steps.count - 1)
            let left = steps.indices.filter { goesUp ? Double($0) > here + 0.1 : Double($0) < here - 0.1 }
            let points = left.map { steps[$0] }
            return Climb(ahead: goesUp ? points + [Ways.stairTop] : points.reversed() + foot.reversed(), goesUp: goesUp)
        case .flight: return nil  // straight ahead is all it takes
        }
    }

    /// Whether someone on a floor walks right into the stair, going this way (one metre long). `isHeld` when the last step
    /// wasn't taken, whatever it met.
    public func isStair(ahead way: Point, of walker: Walker, isHeld: Bool) -> Bool {
        guard case .floor(let deck) = walker.footing, deck <= .gallery else { return false }
        let middle = FloorPlan.stair - walker.point, far = middle.length
        guard far > 0.1, (way.x * middle.x + way.y * middle.y) / far > 0.5 else { return false }
        if deck == .hall { return (walker.point + way * 0.12).distance(to: FloorPlan.stair) < FloorPlan.stairOut + 0.3 }
        let next = walker.point + way * 0.35
        return next.distance(to: FloorPlan.stair) < 4.7 && (isHeld || !isFree(next, deck))
    }
}

extension Walker {
    /// Why a step isn't taken.
    public enum Refusal: String, Sendable, Hashable {
        case plan = "floor plan", model = "3D model", person = "person in the way", lift = "lift platform isn't here"
        case outside = "outside the open space", preparing = "open space not read yet"
    }

    /// What keeps them from a step this way, as far as the plan knows.
    public func refusal(_ way: Point, _ ways: Ways, _ around: Around) -> Refusal? {
        let next = point + way
        if around.others.contains(where: {
            next.distance(to: $0) < Walker.apart && next.distance(to: $0) < point.distance(to: $0)
        }) {
            return .person
        }
        var there = self
        there.shift(to: next)
        if there.isInLift, abs(around.lift - deck.height) > 0.05 { return .lift }
        if case .floor(let deck) = footing, !ways.isFree(next, deck) { return .plan }
        return nil
    }
}

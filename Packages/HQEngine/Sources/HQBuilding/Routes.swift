import Foundation

extension Ways {
    private func walk(_ begin: Point, _ finish: Point, _ deck: Deck, _ look: Look) -> [Point]? {
        guard let grid = grids[deck]?[look], let start = grid.nearest(begin), let end = grid.nearest(finish) else {
            return nil
        }
        guard let path = grid.search(from: start, goal: grid.point(end), done: { $0 == end }) else { return nil }
        // The exact ends take the place of their tiles where that keeps the way clear.
        return [begin]
            + grid.pulled(path).dropFirst(grid.clear(begin, path.count > 1 ? path[1] : path[0]) ? 1 : 0).dropLast(
                path.count > 1 && grid.clear(path[path.count - 1], finish) ? 1 : 0) + [finish]
    }

    /// From a point to the nearest place on the lane: the way there, and which lane point it is.
    private func toLane(_ spot: Point) -> ([Point], Int)? {
        guard let grid = grids[.hall]?[.toolbot], let start = grid.nearest(spot) else { return nil }
        guard let path = grid.search(from: start, goal: nil, done: { laneTiles[$0] != nil }),
            let node = path.last.flatMap(grid.index).flatMap({ laneTiles[$0] })
        else { return nil }
        return ([spot] + grid.pulled(path).dropFirst() + [lanePoints[node]], node)
    }

    private func onFloor(_ begin: Point, _ finish: Point, _ deck: Deck, _ look: Look) -> [Route.Step]? {
        func steps(_ points: [Point], _ kind: Route.Kind) -> [Route.Step] {
            points.map { Route.Step(point: $0, height: deck.height + Ways.rise($0, deck), deck: deck, kind: kind) }
        }
        guard look == .toolbot, deck == .hall else { return walk(begin, finish, deck, look).map { steps($0, .floor) } }
        if begin.distance(to: finish) < 2.5, let near = walk(begin, finish, deck, look),
            Route(steps: steps(near, .floor)).length < 3.5
        {
            return steps(near, .floor)
        }
        guard let (joining, position) = toLane(begin), let (off, other) = toLane(finish),
            let lane = alongLane(position, other)
        else { return nil }
        return steps(joining, .floor) + steps(lane, .lane) + steps(off.reversed(), .floor)
    }

    /// The hub is a low step up, with a ramp at two of its sides.
    public static func rise(_ spot: Point, _ deck: Deck) -> Double {
        guard deck == .hall else { return 0 }
        let hub = FloorPlan.zone("hub")
        let local = spot - hub.cell.center, side = FloorPlan.platform.wide, reach = side + ramp
        for turn in [0.0, 180.0] {
            let across = local.turned(-turn)
            if abs(across.y) < 0.8, across.x > side - 0.46, across.x < reach {
                return FloorPlan.hubHeight * max(0, min(1, (reach - across.x) / ramp))
            }
        }
        return Shape.inside(spot, FloorPlan.rug(of: hub.cell, isHub: true)) ? FloorPlan.hubHeight : 0
    }

    /// How far a ramp reaches into the hall.
    private static let ramp = 0.66

    /// Before the first step, clear of the railing.
    public static let stairFoot = FloorPlan.stair + Point.at(336, 3.85)
    public static let stairTop = FloorPlan.stair + Point(1.1, 2.9)
    /// The spiral, from the hall up.
    static let spiral: [Route.Step] = (0...24).map { position in
        let share = Double(position) / 24
        let spot =
            FloorPlan.stair
            + Point.at(FloorPlan.stairFoot + (FloorPlan.stairHead - FloorPlan.stairFoot) * share, FloorPlan.stairMiddle)
        return Route.Step(
            point: spot, height: FloorPlan.deck * share, deck: position == 24 ? .gallery : .hall, kind: .stair)
    }

    /// The way from one place to another, or nil if there is none (a test makes sure there always is).
    public func route(from begin: Spot, to finish: Spot, _ look: Look) -> Route? {
        let isSameFloor = begin.deck == finish.deck
        if isSameFloor, begin.deck != .gallery || Ways.island(begin.point) == Ways.island(finish.point) {
            return onFloor(begin.point, finish.point, begin.deck, look).map(Route.init)
        }
        guard look == .human, max(begin.deck, finish.deck) <= .gallery else { return byLift(begin, finish, look) }
        // Down to the hall, along it, and up again.
        guard let (down, from) = toGround(begin), let (climb, goal) = toGround(finish),
            let along = onFloor(from, goal, .hall, look)
        else { return nil }
        return Route(steps: down + along + climb.reversed())
    }

    /// From a mezzanine to the foot of its stair; from the hall it is nothing.
    private func toGround(_ spot: Spot) -> ([Route.Step], Point)? {
        guard spot.deck == .gallery else { return ([], spot.point) }
        let flight = Ways.flight(Ways.island(spot.point)), top = flight?.after ?? Ways.stairTop
        guard let first = onFloor(spot.point, top, .gallery, .human) else { return nil }
        let steps = (flight?.steps ?? Ways.spiral).reversed()
        return (first + steps, flight?.before ?? Ways.stairFoot)
    }

    private func byLift(_ begin: Spot, _ finish: Spot, _ look: Look) -> Route? {
        // The lift doesn't stop at the wing's mezzanine or at the second floor.
        func gate(_ deck: Deck) -> Point {
            deck == .roof ? Wing.liftDoor : FloorPlan.Place.lift.center + Point(0, deck == .hall ? -1.6 : 1.7)
        }
        func isAway(_ spot: Spot) -> Bool { spot.deck == .gallery && Ways.island(spot.point) != .hall }
        guard look == .human || !isAway(begin) && !isAway(finish) else { return nil }
        let from = isAway(begin) ? .hall : begin.deck, goal = isAway(finish) ? .hall : finish.deck
        guard let one = route(from: begin, to: Spot(gate(from), deck: from), look),
            let two = route(from: Spot(gate(goal), deck: goal), to: finish, look)
        else { return nil }
        func cabin(_ deck: Deck) -> Point { deck == .roof ? Wing.liftHead : FloorPlan.Place.lift.center }
        // The shaft ends in another place on the roof: nobody is seen on the way there.
        let isHidden = max(from, goal) == .roof
        let ride = [
            Route.Step(point: cabin(from), height: from.height, deck: from, kind: .floor),
            Route.Step(point: cabin(goal), height: goal.height, deck: goal, kind: isHidden ? .hidden : .lift),
        ]
        return Route(steps: one.steps + ride + two.steps)
    }
}

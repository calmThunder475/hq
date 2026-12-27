import Foundation

/// A route, point by point. Heights are metres above the floor of the hall.
public struct Route: Hashable, Sendable {
    public enum Kind: Sendable, Hashable {
        case floor, lane, stair, lift
        /// In the lift to the roof, out of sight.
        case hidden
    }
    public struct Step: Hashable, Sendable {
        public let point: Point
        public let height: Double
        public let deck: Deck
        /// How this point was reached.
        public let kind: Kind
    }
    public var steps: [Step]
    public var length: Double {
        zip(steps, steps.dropFirst()).reduce(0) {
            $0 + hypot($1.0.point.distance(to: $1.1.point), $1.0.height - $1.1.height)
        }
    }
    public func uses(_ kind: Kind) -> Bool { steps.contains { $0.kind == kind } }
}

/// The ways through a building: a fine grid of free floor for each deck and look, and the robots' lane on top. People walk
/// anywhere and take the stair; robots follow the lane, leave it only at the ends, and take the lift.
public struct Ways: Sendable {
    static let tile = 0.25
    private static func room(_ look: Look) -> Double { look == .human ? 0.24 : 0.3 }

    private(set) var grids: [Deck: [Look: Grid]] = [:]
    /// What stands on each floor, and where the hall ends.
    private(set) var solids: [Deck: [Shape]] = [:]
    let front: Double
    /// The items that are there.
    let perks: Set<Perk>
    public private(set) var lanePoints: [Point] = []
    private var laneLinks: [[(Int, Double)]] = []
    /// Tile → the lane point at it.
    private(set) var laneTiles: [Int: Int] = [:]

    public init(_ building: Building) {
        front = building.front
        let perks = building.perks, ground = Ways.hall(building) + Ways.wing(building)
        let upstairs = Ways.gallery + Ways.upstairs(building)
        self.perks = perks
        solids = [.hall: ground, .gallery: upstairs]
        if perks.contains(.terrace) { solids[.roof] = Ways.terraceSolids }
        for look in Look.allCases {
            let room = Ways.room(look)
            grids[.hall, default: [:]][look] = Ways.ground(look, front, ground)
            // Only people take the stairs to the wing's mezzanine and the second floor.
            let isPerson = look == .human
            grids[.gallery, default: [:]][look] = Grid(
                FloorPlan.west, isPerson ? 0 : FloorPlan.galleryStart, isPerson ? Wing.east : FloorPlan.east,
                FloorPlan.long
            ) { spot in
                (isPerson ? Ways.isUpstairs(spot, room, perks) : Ways.onGallery(spot, room))
                    && !upstairs.contains { $0.covers(spot, margin: room) }
            }
            if isPerson, perks.contains(.terrace) {
                let box = Wing.terrace
                grids[.roof] = [
                    look: Grid(box.left, box.near, box.right, box.far) { spot in
                        Ways.onTerrace(spot, room) && !Ways.terraceSolids.contains { $0.covers(spot, margin: room) }
                    }
                ]
            }
            for level in building.levels {
                let used = building.extras.filter { $0.cell.deck == level && $0.department != nil }
                let solid = used.flatMap { Ways.pods($0.cell) } + Ways.liftSides
                solids[level] = solid
                grids[level, default: [:]][look] = Grid(FloorPlan.west, 0, FloorPlan.east, FloorPlan.long) { spot in
                    Ways.indoors(spot, front: 0, room) && !solid.contains { $0.covers(spot, margin: room) }
                }
            }
        }
        layLane(FloorPlan.lanes(rows: building.rows))
    }

    static func indoors(_ spot: Point, front: Double, _ room: Double) -> Bool {
        spot.x > FloorPlan.west + room && spot.x < FloorPlan.east - room && spot.y > front + room
            && spot.y < FloorPlan.long - room
    }

    /// Robots stay in the hall. People go into the play zone and the gym, but never into the garage.
    private static func ground(_ look: Look, _ front: Double, _ solid: [Shape]) -> Grid {
        let room = Ways.room(look), isPerson = look == .human
        return Grid(FloorPlan.west - 1.5, front, isPerson ? Wing.east : FloorPlan.east, FloorPlan.long) { spot in
            // The door is the only way through the west wall.
            if spot.x < FloorPlan.west + room { return spot.y > 1.35 + room && spot.y < 4.15 - room }
            guard
                isPerson
                    ? onGround(spot, front: front, room) && isForStaff(spot, room) : indoors(spot, front: front, room),
                isPerson || !stepsUp(spot)
            else { return false }
            return !solid.contains { $0.covers(spot, margin: room) }
        }
    }

    /// The rim of the hub's platform is a step, except at its two ramps.
    private static func stepsUp(_ spot: Point) -> Bool {
        let hub = FloorPlan.zone("hub"), local = spot - hub.cell.center
        guard
            Shape.edges(FloorPlan.rug(of: hub.cell, isHub: true)).contains(where: {
                Shape.distance(spot, $0.0, $0.1) < 0.2
            })
        else {
            return false
        }
        return ![0.0, 180.0].map { local.turned(-$0) }.contains { abs($0.y) < 0.6 && $0.x > 0 }
    }

    // MARK: The lane

    private mutating func layLane(_ lanes: [[Point]]) {
        var owner: [Int] = []
        for (line, points) in lanes.enumerated() {
            for spot in Ways.stepped(points) {
                laneLinks.append([])
                lanePoints.append(spot)
                if owner.last == line { link(lanePoints.count - 2, lanePoints.count - 1) }
                owner.append(line)
            }
        }
        for (one, other) in Ways.joints(lanePoints, owner) { link(one, other) }
        guard var grid = grids[.hall]?[.toolbot] else { return }
        for (position, spot) in lanePoints.enumerated() {
            guard let tile = grid.index(spot) else { continue }
            grid.free[tile] = true
            laneTiles[tile] = position
        }
        grids[.hall]?[.toolbot] = grid
    }

    /// Where a robot can go from one line to another: where two touch, and at the end of a branch, which may lie a
    /// little beside the line it joins.
    private static func joints(_ points: [Point], _ owner: [Int]) -> [(Int, Int)] {
        var found: [(Int, Int)] = []
        for one in points.indices {
            for other in points.indices where other > one && owner[one] != owner[other] {
                if points[one].distance(to: points[other]) < 0.32 { found.append((one, other)) }
            }
        }
        let ends = points.indices.filter { spot in
            spot == 0 || owner[spot - 1] != owner[spot] || spot == points.count - 1 || owner[spot + 1] != owner[spot]
        }
        for end in ends {
            let near = points.indices.filter { owner[$0] != owner[end] }
                .min { points[$0].distance(to: points[end]) < points[$1].distance(to: points[end]) }
            if let near, points[near].distance(to: points[end]) < 1.0 { found.append((end, near)) }
        }
        return found
    }

    /// A line in steps of at most 30 cm.
    static func stepped(_ line: [Point]) -> [Point] {
        [line[0]]
            + zip(line, line.dropFirst()).flatMap { begin, finish in
                let pieces = max(1, Int((begin.distance(to: finish) / 0.3).rounded(.up)))
                return (1...pieces).map { begin.toward(finish, Double($0) / Double(pieces)) }
            }
    }

    private mutating func link(_ begin: Int, _ finish: Int) {
        let far = lanePoints[begin].distance(to: lanePoints[finish])
        laneLinks[begin].append((finish, far))
        laneLinks[finish].append((begin, far))
    }

    func alongLane(_ begin: Int, _ finish: Int) -> [Point]? {
        var cost = [Double](repeating: .infinity, count: lanePoints.count),
            from = [Int](repeating: -1, count: lanePoints.count)
        var heap = Heap()
        cost[begin] = 0
        heap.push(0, begin)
        while let (_, here) = heap.pop() {
            if here == finish {
                return Ways.back(from: here) { from[$0] < 0 ? nil : from[$0] }.map { lanePoints[$0] }
            }
            for (next, far) in laneLinks[here] where cost[here] + far < cost[next] {
                cost[next] = cost[here] + far
                from[next] = here
                heap.push(cost[next] + lanePoints[next].distance(to: lanePoints[finish]), next)
            }
        }
        return nil
    }

    public var laneIsOnePiece: Bool { lanePoints.indices.allSatisfy { alongLane(0, $0) != nil } }
}

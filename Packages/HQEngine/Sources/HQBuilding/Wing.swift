import Foundation

/// The east wing (owner change 15): the garage at the entrance end, the play zone and the gym, with a mezzanine on its
/// outer side. Number for number the same as `Art/blender/warehouse/wingplan.py`.
public enum Wing {
    public static let west = FloorPlan.east, east = FloorPlan.east + 14, long = FloorPlan.long
    /// Where the garage ends and the gym begins, along the wing.
    public static let garageEnd = 13.6, gymStart = 34.0
    /// The mezzanine, its stair down to the gym, and the car-sized door in the entrance wall.
    public static let deck = FloorPlan.Box(left: 29.4, near: 22.6, right: east - 0.2, far: 45)
    public static let roller = (left: 27.2, right: 32.8, high: 4.0)
    static let stair = Flight(foot: Point(33.1, 51.8), top: Point(33.1, 45), half: 0.7)

    public enum Zone: String, CaseIterable, Sendable {
        case garage, play, gym, deck

        public var title: String {
            switch self {
            case .garage: "Garage"
            case .play: "Play zone"
            case .gym: "Gym"
            case .deck: "Wing mezzanine"
            }
        }
        public var box: FloorPlan.Box {
            switch self {
            case .garage: .init(left: west, near: 0, right: east, far: garageEnd)
            case .play: .init(left: west, near: garageEnd, right: east, far: gymStart)
            case .gym: .init(left: west, near: gymStart, right: east, far: long)
            case .deck: Wing.deck
            }
        }
        public var floor: Deck { self == .deck ? .gallery : .hall }
        /// Where its name is in the overview, and where the owner stands to look at it.
        public var name: Point {
            switch self {
            case .garage: Point(30.4, 5.4)
            case .play: Point(27.2, 14.8)
            case .gym: Point(27.6, 35.0)
            case .deck: Point(31.6, 34.6)
            }
        }
        var stand: Spot {
            switch self {
            case .garage: Spot(Point(29.6, 11.6), facing: 140)
            case .play: Spot(Point(21.2, 24.7), facing: -60)
            case .gym: Spot(Point(29.4, 36.0), facing: 20)
            case .deck: Spot(Point(30.2, 33.0), facing: -120, deck: .gallery)
            }
        }
    }

    /// Painted bays, noses to the glass, and the car in each. They are only parked: nothing ever moves them.
    public static let cars = ["hypercar", "tourer", "classic", "offroader"].enumerated().map { index, name in
        (name: name, spot: Spot(Point(23.4, 1.7 + 3.1 * Double(index)), facing: -90))
    }

    /// Something that stands in the wing. Without a perk it is there from level 1.
    public struct Thing: Hashable, Sendable, Identifiable {
        public let id: String
        public let model: String
        public let zone: Zone
        public let spot: Spot
        /// Half the space it takes, and what stays clear round it.
        public let half: Point
        public let clear: Double
        public let perk: Perk?

        public var box: FloorPlan.Box {
            let middle = spot.point
            return .init(
                left: middle.x - half.x, near: middle.y - half.y, right: middle.x + half.x, far: middle.y + half.y)
        }
    }

    public static let things: [Thing] = {
        func thing(
            _ id: String, _ zone: Zone, _ x: Double, _ y: Double, _ half: (Double, Double), _ clear: Double = 0,
            _ perk: Perk? = nil, model: String? = nil, turn: Double = 0
        ) -> Thing {
            Thing(
                id: id, model: model ?? id, zone: zone, spot: Spot(Point(x, y), facing: turn, deck: zone.floor),
                half: Point(half.0, half.1), clear: clear, perk: perk)
        }
        var out = (0..<8).map {
            thing(
                "arcade \($0)", .play, 33.4, 15 + 0.95 * Double($0), (0.45, 0.4), 0, $0 < 3 ? nil : .arcadeRow,
                model: "arcade_\($0 % 4)", turn: -90)
        }
        out += (0..<4).map {
            thing(
                "treadmill \($0)", .gym, 21.9, 45.6 + 1.3 * Double($0), (0.95, 0.45), 0, $0 < 2 ? nil : .machines,
                model: "treadmill")
        }
        out += (0..<3).map {
            thing(
                "rower \($0)", .gym, 24.7 + 1.2 * Double($0), 46.4, (0.3, 1.2), 0, $0 < 1 ? nil : .machines,
                model: "rower")
        }
        out += (0..<4).map {
            thing("nap pod \($0)", .deck, 32.5, 36.6 + 2.2 * Double($0), (1.1, 0.6), 0, .napPods, model: "nap_pod")
        }
        return out + [
            thing("pool", .play, 23.4, 17.3, (1.4, 0.78), 1.2, .pool),
            thing("table_tennis", .play, 28.4, 17.3, (0.77, 1.37), 1.0, .tableTennis),
            thing("foosball", .play, 23.4, 21.7, (0.75, 0.4), 0.8, .foosball),
            thing("putting_green", .play, 21.8, 28.9, (0.8, 3.6), 0.3, .puttingGreen),
            thing("slide", .play, 27.3, 27.6, (1.95, 1.95), 0.6, .slide),
            thing("aquarium", .play, 24.3, 33.6, (3.0, 0.35), 0.6, .aquarium),
            thing("court", .gym, 24.9, 39.4, (4.0, 4.2), 0.3, .court),
            thing("boxing_bag", .gym, 29.2, 46.2, (0.6, 0.6), 0.6, .boxingBag),
            thing("weights", .gym, 31.5, 48.6, (0.35, 1.3)), thing("bench", .gym, 29.9, 49.2, (0.7, 0.35), 0.3),
            thing("yoga", .gym, 31.6, 39.4, (1.6, 2.6), 0.3),
            thing("climbing_wall", .gym, 26, 53, (4.2, 1.3), 0.4, .climbingWall),
            thing("karaoke", .deck, 31.9, 24.4, (1.6, 1.4), 0.3, .karaoke),
        ]
    }()

    /// What stands there with these items, and what is switched off and has its place kept in floor tape.
    public static func things(_ perks: Set<Perk>) -> [Thing] {
        things.filter { $0.perk.map(perks.contains) ?? true }
    }
    public static func tape(_ perks: Set<Perk>) -> [Thing] {
        things.filter { $0.perk.map(perks.contains) == false && $0.model != "arcade" }
    }

    // MARK: In the hall itself

    public static let pantry = Point(-18, 14.2)
    public static let moreBooths = [26.9, 28.1, 33.0].map { Spot(Point(19.3, $0), facing: -90) }
    public static let podcast = FloorPlan.Box(left: 16.4, near: 49, right: 19.6, far: 51.7)
    public static let barista = Point(13.6, 49.95)

    /// The roof terrace behind the brick wall. The lift's head stands on it; people come out in front of that.
    public static let terrace = FloorPlan.Box(left: -10, near: long + 0.5, right: 5.6, far: long + 7)
    public static let liftHead = Point(-2.5, terrace.near + 1.2), liftDoor = Point(-2.5, terrace.near + 2.7)
    /// Where the lift's platform is on a floor.
    public static func shaft(_ deck: Deck) -> Point { deck == .roof ? liftHead : FloorPlan.Place.lift.center }
    static let seats = [Point(-7.3, terrace.near + 3.6), Point(1.8, terrace.near + 3.6)]

    /// The second floor of desks over the spare bay: a wood platform, its landing and its stair along the front.
    public static let upper = FloorPlan.Cell(2, 0, deck: .gallery)
    static let upperHalf = Point(4.5, 4.2), upperCut = 1.0
    static let landing = FloorPlan.Box(left: 9.8, near: 2.9, right: 10.9, far: 4.1)
    static let upperStair = Flight(foot: Point(17.3, 3.5), top: Point(10.9, 3.5), half: 0.6)

    // MARK: The slide

    /// The plank from the mezzanine to the slide, and the way down: once and a quarter round.
    static let slide = Point(27.3, 27.6), plank = FloorPlan.Box(left: 28.5, near: 27.15, right: 29.5, far: 28.05)
    public struct Bend: Hashable, Sendable { public let point: Point, height: Double }
    /// The middle of the slide from the top to the floor.
    public static let ride: [Bend] = (0...60).map { step in
        let share = Double(step) / 60
        return Bend(
            point: slide + Point.at(450 * share, 1.35), height: (FloorPlan.deck + 0.05) * (1 - share) + 0.35 * share)
    }
    /// Where you get up again.
    public static let slideEnd = Spot(Point(25.4, 29.6), facing: 60)
    /// Whether someone on the mezzanine has stepped onto the slide.
    public static func isOnSlide(_ point: Point, _ deck: Deck) -> Bool {
        deck == .gallery && point.x < plank.left + 0.45 && point.x > plank.left - 0.3 && abs(point.y - slide.y) < 0.5
    }
}

/// A straight stair between the ground and a mezzanine.
struct Flight: Hashable, Sendable {
    let foot: Point
    let top: Point
    /// Half its width.
    let half: Double

    var length: Double { foot.distance(to: top) }
    private var way: Point { (top - foot) * (1 / length) }
    /// How far up a point is, 0 to 1, or nil beside the stair.
    func share(of point: Point, room: Double) -> Double? {
        let local = point - foot
        guard abs(local.x * -way.y + local.y * way.x) < half - room else { return nil }
        return (local.x * way.x + local.y * way.y) / length
    }
    /// Before the first step, and behind the last.
    var before: Point { foot - way * 0.6 }
    var after: Point { top + way * 0.45 }
    /// The space it takes on the ground.
    var body: Shape {
        let middle = foot.toward(top, 0.5)
        return abs(way.x) > abs(way.y)
            ? .box(middle, length / 2, half + 0.05, turn: 0) : .box(middle, half + 0.05, length / 2, turn: 0)
    }
    var steps: [Route.Step] {
        (0...12).map {
            let share = Double($0) / 12
            return Route.Step(
                point: foot.toward(top, share), height: FloorPlan.deck * share, deck: $0 == 12 ? .gallery : .hall,
                kind: .stair)
        }
    }
}

// MARK: Ways through it

extension Ways {
    /// On the ground, the garage included: that one is for the owner only.
    static func onGround(_ spot: Point, front: Double, _ room: Double) -> Bool {
        indoors(spot, front: front, room)
            || (spot.x > FloorPlan.east - room && spot.x < Wing.east - room && spot.y > room
                && spot.y < FloorPlan.long - room)
    }
    /// Under the roof, on the ground.
    public static func isIndoors(_ spot: Point, front: Double) -> Bool { onGround(spot, front: front, 0) }
    /// Where employees go in the wing: never into the garage.
    static func isForStaff(_ spot: Point, _ room: Double) -> Bool {
        spot.x < FloorPlan.east - room || spot.y > Wing.garageEnd + 0.1 + room
    }

    /// Parts of the mezzanine that no floor joins.
    public enum Island: Hashable, Sendable { case hall, wing, upper }
    public static func island(_ point: Point) -> Island {
        point.x > FloorPlan.east ? .wing : point.y < FloorPlan.galleryStart && point.x > FloorPlan.edge ? .upper : .hall
    }
    static func flight(_ island: Island) -> Flight? {
        switch island {
        case .hall: nil
        case .wing: Wing.stair
        case .upper: Wing.upperStair
        }
    }

    static func onWingDeck(_ spot: Point, _ room: Double, _ perks: Set<Perk>) -> Bool {
        let deck = Wing.deck, plank = Wing.plank
        let isOnDeck =
            spot.x > deck.left + room && spot.x < deck.right - room && spot.y > deck.near + room
            && spot.y < deck.far - room
        guard perks.contains(.slide) else { return isOnDeck }
        return isOnDeck
            || (spot.x > plank.left - 0.3 && spot.x < deck.left + 0.5 && abs(spot.y - Wing.slide.y) < 0.42 - room / 2)
    }

    /// The platform with its cut corners, and the landing of its stair.
    static func onUpperFloor(_ spot: Point, _ room: Double) -> Bool {
        let local = spot - Wing.upper.center, half = Wing.upperHalf, landing = Wing.landing
        let across = Swift.abs(local.x), along = Swift.abs(local.y)
        let isOnFloor =
            across < half.x - room && along < half.y - room
            && across + along < half.x + half.y - Wing.upperCut - room * 1.41421356
        let isOnLanding =
            spot.x > landing.left + room && spot.x < landing.right - room / 2 && spot.y > landing.near + room
            && spot.y < landing.far + room + 0.1
        return isOnFloor || isOnLanding
    }

    /// On any of the mezzanines.
    public static func isUpstairs(_ spot: Point, _ room: Double, _ perks: Set<Perk>) -> Bool {
        onGallery(spot, room) || onWingDeck(spot, room, perks)
            || (perks.contains(.upperFloor) && onUpperFloor(spot, room))
    }

    static func onTerrace(_ spot: Point, _ room: Double) -> Bool {
        let box = Wing.terrace
        return spot.x > box.left + room && spot.x < box.right - room && spot.y > box.near + room
            && spot.y < box.far - room
    }

    /// The glass between hall and wing with its three doors, the walls inside the wing, the cars, and what stands there.
    static func wing(_ building: Building) -> [Shape] {
        func wall(_ from: Point, _ goal: Point) -> Shape {
            .box(from.toward(goal, 0.5), abs(goal.x - from.x) / 2 + 0.03, abs(goal.y - from.y) / 2 + 0.03, turn: 0)
        }
        let perks = building.perks, west = Wing.west
        var out: [Shape] = [], near = 0.0
        for door in FloorPlan.wingDoors {
            out.append(wall(Point(west, near), Point(west, door.spot.point.y - door.wide / 2)))
            near = door.spot.point.y + door.wide / 2
        }
        out.append(wall(Point(west, near), Point(west, Wing.long)))
        out.append(wall(Point(west, Wing.garageEnd), Point(Wing.east, Wing.garageEnd)))
        out.append(wall(Point(west, Wing.gymStart), Point(27.5, Wing.gymStart)))
        out.append(wall(Point(29.3, Wing.gymStart), Point(Wing.east, Wing.gymStart)))
        out += Wing.cars.map { .box($0.spot.point, 2.45, 1.05, turn: 0) }
        out += [.box(Point(33.3, 11.6), 0.32, 1.22, turn: 0), .circle(Point(33.3, 8.6), 0.36)]
        out += (0..<5).map { .circle(Point(Wing.deck.left + 0.15, Wing.deck.near + 0.3 + 5.45 * Double($0)), 0.2) }
        out.append(Wing.stair.body)
        for thing in Wing.things(perks) where thing.zone != .deck { out += solids(of: thing) }
        if perks.contains(.pantry) { out.append(.box(Wing.pantry + Point(-0.8, 0.15), 0.38, 1.7, turn: 0)) }
        if perks.contains(.phoneRow) { out += Wing.moreBooths.flatMap(booth) }
        if perks.contains(.barista) { out.append(.circle(Wing.barista, 0.25)) }
        if perks.contains(.podcast) {
            let box = Wing.podcast, middle = Point((box.left + box.right) / 2, (box.near + box.far) / 2)
            out += glass(box, FloorPlan.podcastDoor)
            out += [.circle(middle + Point(0, -0.1), 0.62)] + [-1.0, 1].map { .circle(middle + Point($0, -0.1), 0.28) }
        }
        if perks.contains(.upperFloor) {
            let middle = Wing.upper.center
            out.append(.box(Point(14.6, 3.5), 2.7, 0.65, turn: 0))
            out += [(-3.6, -2.9), (3.6, -2.9), (-3.6, 2.9), (3.6, 2.9)].map {
                .circle(middle + Point($0.0, $0.1), 0.14)
            }
        }
        return out
    }

    /// Four glass walls with a gap where the door is, on whichever side that may be.
    private static func glass(_ box: FloorPlan.Box, _ door: Door) -> [Shape] {
        let corners = box.outline, here = door.spot.point
        return zip(corners, corners.dropFirst() + [corners[0]]).flatMap { from, goal -> [Shape] in
            func wall(_ one: Point, _ other: Point) -> Shape {
                .box(
                    one.toward(other, 0.5), abs(other.x - one.x) / 2 + 0.02, abs(other.y - one.y) / 2 + 0.02, turn: 0)
            }
            guard Shape.distance(here, from, goal) < 0.05 else { return [wall(from, goal)] }
            let long = from.distance(to: goal), far = from.distance(to: here), half = door.wide / 2
            return [
                wall(from, from.toward(goal, (far - half) / long)), wall(from.toward(goal, (far + half) / long), goal),
            ]
        }
    }

    /// Most things fill their place; a court, a mat and a green are floor.
    private static func solids(of thing: Wing.Thing) -> [Shape] {
        let middle = thing.spot.point
        switch thing.id {
        case "court": return [.box(middle + Point(0, 4.0), 0.12, 0.12, turn: 0)]
        case "yoga":
            return [
                .circle(middle + Point(-1.2, 2.2), 0.3), .circle(middle + Point(1.2, 2.2), 0.27),
                .circle(middle + Point(1.3, -2.3), 0.28),
            ]
        case "putting_green": return []
        case "slide": return [.circle(middle, 1.8)]
        case "karaoke":
            let box = thing.box
            return glass(box, FloorPlan.karaokeDoor)
                + [.box(middle + Point(-0.3, -0.9), 0.95, 0.42, turn: 0), .circle(middle + Point(0.8, 0.5), 0.08)]
        default: return [.box(middle, thing.half.x, thing.half.y, turn: 0)]
        }
    }

    /// What stands on the mezzanines because of an item, and in the wing.
    static func upstairs(_ building: Building) -> [Shape] {
        let perks = building.perks, sofa = Point(31.7, 31.2)
        var out = [-0.85, 0.85].map { Shape.circle(sofa + Point($0, 0.2), 0.4) } + [.circle(sofa, 0.32)]
        out += [(33.2, 29.0), (30.0, 34.0), (30.0, 44.2)].map { .circle(Point($0.0, $0.1), 0.28) }
        for thing in Wing.things(perks) where thing.zone == .deck { out += solids(of: thing) }
        if perks.contains(.upperFloor) { out += pods(Wing.upper) }
        return out
    }

    static let terraceSolids: [Shape] =
        // Behind the sofas, between the planters, nobody walks.
        Wing.seats.map { .box($0 + Point(0, 2.3), 1.9, 0.65, turn: 0) }
        + [-1.0, 1].map { .box(Wing.liftHead + Point($0 * 1.12, 0), 0.06, 1.1, turn: 0) }
        + [.box(Wing.liftHead + Point(0, -1.12), 1.15, 0.06, turn: 0)]
        + Wing.seats.flatMap { group -> [Shape] in
            [.box(group + Point(0, 1.2), 1.5, 0.45, turn: 0), .circle(group, 0.5)]
                + [-1.3, 1.3].map { .circle(group + Point($0, -0.5), 0.4) }
        }
        + [-9.4, -5.4, -0.6, 3.9].map { .circle(Point($0, Wing.terrace.far - 0.7), 0.35) }
}

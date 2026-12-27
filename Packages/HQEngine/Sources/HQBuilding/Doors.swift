import Foundation

/// A sliding glass door: a gap in a room's front that opens for whoever comes near.
public struct Door: Hashable, Sendable, Identifiable {
    /// The middle of the gap, looking into the room.
    public let spot: Spot
    public let wide: Double
    public let high: Double
    public var id: Spot { spot }

    /// Where the open door slides to, from its own point of view.
    static let reach = 1.5
    public func isNear(_ point: Point, _ deck: Deck) -> Bool {
        deck == spot.deck && point.distance(to: spot.point) < Door.reach
    }
}

extension FloorPlan {
    /// A phone or focus booth: half its width and depth, and its glass front.
    static let booth = (wide: 0.49, deep: 0.45, front: 0.43)
    static let phoneBooths = [Point(-18.5, 24.6), Point(-18.5, 26.2)].map { Spot($0, facing: 90) }
    static let focusBooths = (0..<3).map {
        Spot(Point(Place.focus.box.left + 0.5 + Double($0), Place.focus.center.y), deck: .gallery)
    }
    /// The two phone booths of a floor for marketing and sales.
    static func salesBooths(_ cell: Cell) -> [Spot] {
        [-1.95, 1.95].map { Spot(cell.center + Point($0, 3.5), deck: cell.deck) }
    }

    /// The two huddle rooms.
    static let huddles: [Box] = {
        let box = Place.huddle.box
        return [
            Box(left: box.left, near: box.near, right: box.left + 2.9, far: box.far),
            Box(left: box.right - 2.9, near: box.near, right: box.right, far: box.far),
        ]
    }()

    /// The doors of the rooms that never move.
    static let roomDoors: [Door] = {
        let meeting = Place.meeting.box, training = Place.training.box, server = Place.server.box
        let glass = [
            Door(spot: Spot(Point(-4.125, meeting.near), deck: .gallery), wide: 1.25, high: 2.12),
            Door(spot: Spot(Point(training.right, 21.5), facing: 90, deck: .gallery), wide: 1.4, high: 2.12),
            Door(spot: Spot(Point(server.right, 33), facing: 90), wide: 1.2, high: 2.12),
        ]
        return glass
            + huddles.map {
                Door(spot: Spot(Point(($0.left + $0.right) / 2, $0.near), deck: .gallery), wide: 1.25, high: 2.12)
            } + (phoneBooths + focusBooths).map(front)
    }()

    /// From the hall into the garage, the play zone and the gym.
    public static let wingDoors = [12.6, 24.7, 40.0].map {
        Door(spot: Spot(Point(Wing.west, $0), facing: -90), wide: 1.2, high: 2.12)
    }
    static let podcastDoor = Door(
        spot: Spot(Point(Wing.podcast.left + 0.6, Wing.podcast.near)), wide: 1.0, high: 2.12)
    static let karaokeDoor = Door(
        spot: Spot(Point(30.3, 24.9), facing: -90, deck: .gallery), wide: 1.0, high: 2.12)

    static func front(_ booth: Spot) -> Door {
        Door(spot: booth.offset(0, -FloorPlan.booth.front), wide: 0.88, high: 1.98)
    }
}

extension Building {
    /// Every door in the building as it is now, the entrance aside.
    public var doors: [Door] {
        FloorPlan.roomDoors + FloorPlan.wingDoors
            + (perks.contains(.podcast) ? [FloorPlan.podcastDoor] : [])
            + (perks.contains(.karaoke) ? [FloorPlan.karaokeDoor] : [])
            + (perks.contains(.phoneRow) ? Wing.moreBooths.map(FloorPlan.front) : [])
            + staffedZones.filter { model(of: $0) == "marketing" }.compactMap(cell(of:))
            .flatMap(FloorPlan.salesBooths).map(FloorPlan.front)
    }
}

extension Ways {
    /// Three walls and the shelf inside: the front is the door.
    static func booth(_ spot: Spot) -> [Shape] {
        func thing(_ x: Double, _ y: Double, _ long: Double, _ deep: Double) -> Shape {
            .box(spot.offset(x, y).point, long, deep, turn: spot.facing)
        }
        let side = FloorPlan.booth.wide - 0.04
        return [
            thing(-side, 0, 0.04, FloorPlan.booth.deep), thing(side, 0, 0.04, FloorPlan.booth.deep),
            thing(0, 0.24, side, 0.21),
        ]
    }

    /// The walls of a glass room, with its door left open.
    static func walls(_ box: FloorPlan.Box, _ door: Door) -> [Shape] {
        let side = door.wide / 2, here = door.spot.point
        let isEast = door.spot.facing == 90
        return walls(
            box, door: isEast ? (here.y - side, here.y + side) : (here.x - side, here.x + side), east: isEast)
    }

    static let huddles: [Shape] = zip(FloorPlan.huddles, FloorPlan.roomDoors[3...]).flatMap { box, door in
        let middle = Point((box.left + box.right) / 2, (box.near + box.far) / 2)
        return walls(box, door) + [.circle(middle, 0.55)]
            + [45.0, 225, 315].map { .circle(middle + Point.at($0 - 90, 1.0), 0.28) }
    }

    static let server: [Shape] = {
        let box = FloorPlan.Place.server.box, middle = FloorPlan.Place.server.center
        return walls(box, FloorPlan.roomDoors[2]) + [.box(middle + Point(-0.9, 0), 0.35, 2.72, turn: 0)]
    }()
}

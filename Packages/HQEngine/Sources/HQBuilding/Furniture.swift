import Foundation

/// What a path has to go round.
extension Ways {
    /// The two pods of a floor: where the desks meet, and the desks.
    static func pods(_ cell: FloorPlan.Cell) -> [Shape] {
        FloorPlan.pods.flatMap { pod in
            let middle = cell.center + pod.middle
            return [Shape.circle(middle, 0.62)]
                + pod.ways.map {
                    .box(
                        middle + Point.at($0, FloorPlan.reach), FloorPlan.halfDesk.long, FloorPlan.halfDesk.deep,
                        turn: $0)
                }
        }
    }

    /// Boards, plants, shelves and racks: at the back edge, and in the corners beside it.
    static func kit(_ zone: String, in cell: FloorPlan.Cell) -> [Shape] {
        func thing(_ x: Double, _ y: Double, _ long: Double, _ deep: Double, _ turn: Double = 0) -> Shape {
            .box(cell.center + Point(x, y), long, deep, turn: turn)
        }
        func left(_ long: Double, _ deep: Double) -> Shape { thing(-2.475, 2.949, long, deep, 40) }
        let back = thing(0, 3.65, 1.35, 0.28), pin = 0.74
        let plant = Shape.circle(cell.center + Point(2.475, 2.949), 0.32)
        switch zone {
        case "build": return [thing(0, 3.65, 0.93, 0.31), left(0.62, 0.31), plant]
        case "design", "data": return [back, left(pin, 0.28), thing(2.475, 2.949, pin, 0.28, -40)]
        case "marketing":
            return [thing(0, 3.65, 1.15, 0.28)] + FloorPlan.salesBooths(cell).flatMap(booth)
        case "people": return [back, thing(-2.7, -3.15, 0.9, 0.3, -40), left(0.32, 0.32), plant]
        default: return [back, left(0.75, 0.2), plant]
        }
    }
    /// The hub's three boards.
    static let boards: [Shape] = [(-2.3, 2.4, 38.0), (0, 3.25, 0), (2.3, 2.4, -38)].map {
        .box(FloorPlan.hub + Point($0.0, $0.1), 1.1, 0.2, turn: $0.2)
    }

    static let liftSides: [Shape] = [-1.0, 1.0].map {
        .box(FloorPlan.Place.lift.center + Point($0 * 1.1, 0), 0.06, 1.1, turn: 0)
    }

    static func hall(_ building: Building) -> [Shape] {
        var out: [Shape] = boards + shared + liftSides
        for zone in FloorPlan.zones where zone.department != nil && zone.id != "hub" {
            out += pods(zone.cell) + kit(zone.id, in: zone.cell)
        }
        for extra in building.extras where extra.cell.deck == .hall && extra.department != nil {
            out += pods(extra.cell) + kit(building.model(of: extra.id), in: extra.cell)
        }
        for rail in FloorPlan.charging(rows: building.rows) { out.append(.box(rail, 4.5, 0.08, turn: 0)) }
        if building.spare?.id == "spare" { out.append(.circle(FloorPlan.nextHire, 0.16)) }
        return out
    }

    /// What never changes on the ground.
    private static let shared: [Shape] = {
        let hub = FloorPlan.hub, lounge = FloorPlan.Cell(1, 2).center, back = FloorPlan.back
        var out: [Shape] = [.box(hub + Point(0, 0.12), 1.95, 0.52, turn: 0)]
        out += [-3.4, 3.4].map { .circle(hub + Point($0, 1.5), 0.3) }
        out += FloorPlan.sofas.map {
            .box(lounge + Point.at($0.turn, FloorPlan.sofaOut + 0.1), $0.seats * 0.46 + 0.1, 0.45, turn: $0.turn - 90)
        }
        out += [30, 150].map { .circle(lounge + Point.at($0, FloorPlan.armchairOut), 0.4) }
        out += [.circle(lounge + Point(0, 0.1), 0.7), .circle(lounge + Point(1.15, 0.8), 0.28)]
        out += [.circle(lounge + Point(0.2, -1.5), 0.28)]
        out += [(160, 3.9), (200, 3.9), (138, 3.95), (222, 3.95), (0, 3.9), (55, 4.1)].map {
            .circle(lounge + Point.at($0.0, $0.1), 0.32)
        }
        out += [.circle(FloorPlan.stair, FloorPlan.stairOut + 0.03)]
        out += (1...8).map { .box(Point(FloorPlan.edge, Double($0) * FloorPlan.bay), 0.2, 0.2, turn: 0) }
        out += [-3.4, 11.6, 22.4].map { .box(Point($0, back + 0.1), 0.2, 0.2, turn: 0) }
        // The back room's wall and the coffee bar, then the Library.
        out += [
            .box(Point(13.75, back + 3.35), 14.75, 0.08, turn: 0), .box(Point(17.0, back + 0.6), 3, 0.38, turn: 0),
            .box(Point(-8, back + 2.4), 3.4, 0.2, turn: 0), .circle(Point(-8, back + 1), 0.36),
            .circle(Point(-9.6, back + 1.1), 0.36), .circle(Point(-6.4, back + 1.1), 0.36),
        ]
        // The kitchen, the phone booths and the plants beside the ways.
        out += [.box(Point(-16.9, 18.9), 0.38, 3, turn: 0), .box(Point(-19.05, 18.9), 0.35, 3, turn: 0)]
        out += FloorPlan.phoneBooths.flatMap(booth) + server
        out += FloorPlan.plants.map { .circle($0, 0.4) }
        out += FloorPlan.benches.map { .box($0.point, 0.95, 0.24, turn: $0.facing) }
        out += reception
        let shelf = FloorPlan.Place.outbox, care = FloorPlan.Place.care.center
        out += [
            .box(shelf.center, 0.28, 1.8, turn: 0),
            .circle(FloorPlan.Place.unpacking.center + Point(0.95, 0.92), 0.55),
            .box(care + Point(0, 0.45), 0.85, 0.3, turn: 0), .circle(care + Point(0.6, -0.4), 0.2),
        ]
        return out
    }()

    /// The reception by the door: the desk, and the lit wall behind it (owner change 22).
    private static let reception: [Shape] = {
        let middle = FloorPlan.Place.reception.center
        return [
            .box(middle + Point(-0.5, 0), 0.4, 1.3, turn: 0), .box(middle + Point(1.5, 0), 0.1, 1.6, turn: 0),
        ]
    }()

    /// A glass room's four walls, open for `door` (from, to) along one of them.
    static func walls(_ box: FloorPlan.Box, door: (Double, Double), east: Bool) -> [Shape] {
        let minX = box.left, minY = box.near, maxX = box.right, distant = box.far
        func wall(_ begin: Point, _ finish: Point) -> Shape {
            .box(
                begin.toward(finish, 0.5), abs(finish.x - begin.x) / 2 + 0.01, abs(finish.y - begin.y) / 2 + 0.01,
                turn: 0)
        }
        let front =
            east
            ? [
                wall(Point(maxX, minY), Point(maxX, door.0)), wall(Point(maxX, door.1), Point(maxX, distant)),
                wall(Point(minX, minY), Point(maxX, minY)),
            ]
            : [
                wall(Point(minX, minY), Point(door.0, minY)), wall(Point(door.1, minY), Point(maxX, minY)),
                wall(Point(maxX, minY), Point(maxX, distant)),
            ]
        return front + [
            wall(Point(minX, minY), Point(minX, distant)), wall(Point(minX, distant), Point(maxX, distant)),
        ]
    }

    static let gallery: [Shape] = {
        let meeting = FloorPlan.Place.meeting, training = FloorPlan.Place.training
        var out = walls(meeting.box, FloorPlan.roomDoors[0]) + walls(training.box, FloorPlan.roomDoors[1])
        out += [.box(meeting.center, 3.35, 0.6, turn: 0), .box(meeting.center + Point(-4.3, 0), 0.05, 0.95, turn: 0)]
        out += [-1.6, 0.4].map { .box(training.center + Point(0, $0), 1.4, 0.35, turn: 0) }
        out += huddles + FloorPlan.focusBooths.flatMap(booth) + liftSides
        out += [
            .box(FloorPlan.Place.balcony.center + Point(-1.2, 0), 0.45, 1.0, turn: 0),
            .circle(FloorPlan.Place.balcony.center + Point(0.25, 0.95), 0.4),
            .circle(FloorPlan.Place.balcony.center + Point(0.1, -0.2), 0.4),
        ]
        out += FloorPlan.nooks.map { .circle($0, 0.32) }
        out += [(-14.8, 28.8), (-18.9, 33.4), (-14.8, 42.6), (4.4, 60.5), (12.6, 56.8), (27.7, 56.2), (-18.8, 54.4)].map
        { .circle(Point($0.0, $0.1), 0.3) }
        return out
    }()

    public static func onGallery(_ spot: Point, _ room: Double) -> Bool {
        let left =
            spot.x > FloorPlan.west + room && spot.x < FloorPlan.edge - room && spot.y > FloorPlan.galleryStart + room
            && spot.y < FloorPlan.long - room
        let far =
            spot.x > FloorPlan.west + room && spot.x < FloorPlan.east - room && spot.y > FloorPlan.back + room
            && spot.y < FloorPlan.long - room
        let landing =
            spot.x > FloorPlan.stair.x + room && spot.x < FloorPlan.stair.x + 2.15 - room
            && spot.y > FloorPlan.stair.y + 1.8 + room && spot.y < FloorPlan.back + 1
        let lift =
            abs(spot.x - FloorPlan.Place.lift.center.x) < 1.0 - room && spot.y > FloorPlan.Place.lift.box.near + room
            && spot.y < FloorPlan.back + 1
        return left || far || landing || lift
    }
}

import Testing

@testable import HQBuilding

/// The floor plan of round 5 (owner changes 11 and 12): the checks of `test_floorplan.py`, against the plan the app uses.
struct FloorPlanTests {
    private func toLane(_ shape: [Point]) -> Double { FloorPlan.lanes.map { Shape.gap(line: $0, to: shape) }.min()! }
    private var floors: [FloorPlan.Zone] { FloorPlan.zones }

    @Test func theLaneReachesEverything() {
        for zone in floors { #expect(toLane(FloorPlan.outline(zone)) <= 1.75, "\(zone.id)") }
        for place in [FloorPlan.Place.lift, .charging, .unpacking, .outbox] {
            #expect(toLane(place.outline) <= 1.75, "\(place)")
        }
    }

    @Test func theLaneIsOnePieceWithALoopRoundTheHub() {
        #expect(Building().ways.laneIsOnePiece)
        let ring = FloorPlan.lanes[0]
        #expect(ring.first == ring.last)
        #expect(Shape.inside(FloorPlan.zone("hub").cell.center, ring))
    }

    @Test func theLaneNeverCrossesAFloorOrTheStair() {
        for rows in 0...4 {
            for lane in FloorPlan.lanes(rows: rows) {
                for zone in floors {
                    #expect(
                        Shape.gap(line: lane, to: FloorPlan.outline(zone)) >= FloorPlan.lane / 2 - 0.01,
                        "\(zone.id), \(rows) rows")
                }
                for cell in (1...4).prefix(rows).flatMap(FloorPlan.cells(row:)) {
                    #expect(
                        Shape.gap(line: lane, to: FloorPlan.corners(of: cell)) >= FloorPlan.lane / 2 - 0.01,
                        "\(cell), \(rows) rows")
                }
                #expect(
                    zip(lane, lane.dropFirst()).allSatisfy {
                        Shape.distance(FloorPlan.stair, $0, $1) > FloorPlan.stairOut + FloorPlan.lane / 2
                    })
                #expect(Shape.gap(line: lane, to: FloorPlan.Place.outbox.outline) >= FloorPlan.lane / 2 - 0.01)
            }
        }
    }

    @Test func everyWalkwayMeetsTheLaneAtACrossing() {
        let marks = FloorPlan.crossings().map(\.point)
        #expect(marks.count >= 4)
        for (index, one) in marks.enumerated() {
            for two in marks[(index + 1)...] { #expect(one.distance(to: two) > 2) }
        }
        for walk in FloorPlan.walks + FloorPlan.paths {
            for (begin, finish) in zip(walk, walk.dropFirst()) {
                for part in 0...200 {  // step along it: in the lane only while crossing
                    let spot = begin.toward(finish, Double(part) / 200)
                    let far = FloorPlan.lanes.flatMap { zip($0, $0.dropFirst()).map { Shape.distance(spot, $0, $1) } }
                        .min()!
                    if far < FloorPlan.lane / 2 {
                        #expect(marks.contains { $0.distance(to: spot) < FloorPlan.lane }, "\(spot)")
                    }
                }
            }
        }
    }

    @Test func neighbours() {
        func next(_ begin: String, _ finish: String) -> Bool {
            abs(FloorPlan.zone(begin).cell.center.distance(to: FloorPlan.zone(finish).cell.center) - FloorPlan.step)
                < 0.01
        }
        #expect(next("product", "build"))
        #expect(next("product", "design"))
        #expect(next("people", "product"))
        #expect(next("lounge", "hub"))
        #expect(
            FloorPlan.zones.filter { $0.id != "people" && $0.id != "spare" }.allSatisfy {
                $0.cell.center.distance(to: FloorPlan.Place.door.center)
                    > FloorPlan.zone("people").cell.center.distance(to: FloorPlan.Place.door.center)
            })
    }

    @Test func theLiftStopsByTheMeetingRoom() {
        let near = FloorPlan.Place.allCases.filter { $0.upstairs && $0 != .shipped }
            .min {
                Shape.gap($0.outline, FloorPlan.Place.lift.outline)
                    < Shape.gap($1.outline, FloorPlan.Place.lift.outline)
            }
        #expect(near == .meeting)
    }

    @Test func theNewRooms() {
        let clock = FloorPlan.clock, shipped = FloorPlan.Place.shipped.box
        #expect(shipped.left < clock.x && clock.x < shipped.right && shipped.far == FloorPlan.long)
        #expect(FloorPlan.Place.server.box.right < FloorPlan.edge)
        #expect(
            FloorPlan.Place.balcony.box.near < FloorPlan.Place.training.box.near
                && FloorPlan.Place.balcony.box.right < FloorPlan.edge)
        #expect(Shape.inside(FloorPlan.nextHire, FloorPlan.outline(FloorPlan.zone("spare"))))
    }

    @Test(arguments: 0...4) func thereIsRoomToPass(rows: Int) {
        var shapes = floors.map { FloorPlan.outline($0) }
        if rows > 0 { shapes += (1...rows).flatMap(FloorPlan.cells(row:)).map { FloorPlan.corners(of: $0) } }
        for (index, one) in shapes.enumerated() {
            for two in shapes[(index + 1)...] { #expect(Shape.gap(one, two) >= FloorPlan.pass - 0.001) }
        }
        for shape in shapes.dropFirst(floors.count) {
            #expect(Shape.gap(shape, FloorPlan.Place.charging.outline) > 0.5)
        }
    }

    @Test func placesOnOneLevelNeverOverlap() {
        for upper in [true, false] {
            let shapes =
                FloorPlan.Place.allCases.filter { $0.upstairs == upper }.map(\.outline)
                + (upper ? [] : floors.map { FloorPlan.outline($0) })
            for (index, one) in shapes.enumerated() {
                for two in shapes[(index + 1)...] { #expect(Shape.gap(one, two) > 0) }
            }
        }
    }

    // MARK: Owner change 12, more space

    private func box(_ spot: Spot, _ long: Double, _ deep: Double) -> [Point] {
        [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { spot.offset($0.0 * long, $0.1 * deep).point }
    }
    private func corners(_ shape: Shape) -> [Point] {
        switch shape {
        case .box(let middle, let long, let deep, let turn): return box(Spot(middle, facing: turn), long, deep)
        case .circle(let middle, let across): return (0..<12).map { middle + Point.at(Double($0) * 30, across) }
        case .polygon(let points): return points
        }
    }

    @Test func theHallIsHalfAsLargeAgainInWholeBays() {
        let area = (FloorPlan.east - FloorPlan.west) * FloorPlan.long
        #expect(area >= 1.5 * 30.2 * 40.8)
        #expect((area - 1.5 * 3.0.squareRoot() * FloorPlan.radius * FloorPlan.radius) / Double(Roster.all.count) >= 10)
        #expect(FloorPlan.long.truncatingRemainder(dividingBy: FloorPlan.bay) < 1e-9 && FloorPlan.bay == 6.8)
    }

    @Test func mainWalkwaysAreThreeMetresWideAndFree() {
        #expect(FloorPlan.walk >= 3)
        let solid = Ways.hall(.opening())
        for walk in FloorPlan.walks {
            for (begin, finish) in zip(walk, walk.dropFirst()) {
                for part in 0...60 {
                    let spot = begin.toward(finish, Double(part) / 60)
                    #expect(!solid.contains { $0.covers(spot, margin: FloorPlan.walk / 2 - 0.1) }, "\(spot)")
                }
            }
        }
    }

    @Test(arguments: [0, 60]) func thereIsRoomBehindEveryChairAndDock(hires: Int) {
        var building = Building.opening(), random = Seeded(hires + 3)
        for index in 0..<hires {
            let role = Roster.all.randomElement(using: &random)!.role
            building.hire(Worker(role: role, id: "t\(index)", temporary: true))
        }
        let solid = Ways.hall(building).map(corners)
        for zone in building.staffedZones {
            let isHub = zone == "hub", cell = building.cell(of: zone)!
            guard cell.deck == .hall else { continue }
            let spots = building.seats[zone]!.indices.map { FloorPlan.desk($0, in: cell, hub: isHub) }
            #expect(isHub || spots.count == 2 * FloorPlan.seatsPerPod)
            let chairs = spots.map { box($0.offset(0, -0.4), 0.3, 0.3) }
            for (seat, spot) in spots.enumerated() {
                let free = box(spot.offset(0, -0.74 - FloorPlan.behind / 2), 0.3, FloorPlan.behind / 2)
                #expect(solid.allSatisfy { Shape.gap(free, $0) > 0 }, "\(zone) \(seat)")
                #expect(chairs.enumerated().allSatisfy { $0.offset == seat || Shape.gap(free, $0.element) > 0 })
            }
        }
    }

    @Test func podsHaveAtMostFourDesksAndTheSpareBayTakesATeam() {
        #expect(FloorPlan.pods.allSatisfy { $0.ways.count * 2 == FloorPlan.seatsPerPod } && FloorPlan.seatsPerPod <= 4)
        #expect(FloorPlan.seatsPerZone >= 6)
        let spare = FloorPlan.zone("spare")
        for shape in Ways.pods(spare.cell) {
            #expect(corners(shape).allSatisfy { Shape.inside($0, FloorPlan.outline(spare)) })
        }
    }

    @Test(arguments: 0...4) func theLaneIsWideAndKeepsClear(rows: Int) {
        #expect(FloorPlan.lane == 1.2)
        let clear = FloorPlan.lane / 2 + 0.6, lanes = FloorPlan.lanes(rows: rows)
        let cells = floors.filter { $0.id != "hub" && $0.id != "lounge" }.map(\.cell)
        let grown = (1...4).prefix(rows).flatMap(FloorPlan.cells(row:))
        for desk in (cells + grown).flatMap(Ways.pods).map(corners) {
            #expect(lanes.allSatisfy { Shape.gap(line: $0, to: desk) >= clear })
        }
    }

    @Test func quietAndLoudAreApart() {
        let loud = [FloorPlan.Place.coffee, .kitchen].map(\.outline) + [FloorPlan.outline(FloorPlan.zone("lounge"))]
        let quiet =
            [FloorPlan.Place.library, .focus].map(\.outline)
            + ["build", "quality"].map { FloorPlan.outline(FloorPlan.zone($0)) }
        for one in quiet { #expect(loud.allSatisfy { Shape.gap(one, $0) >= FloorPlan.pass }) }
        #expect(FloorPlan.Place.kitchen.box.right < FloorPlan.edge)
        #expect(FloorPlan.Place.coffee.box.left > FloorPlan.columns[1])
    }

    @Test func everyRobotHasAPadAndSomeAreSpare() {
        #expect(FloorPlan.chargers(rows: 0).count > Roster.all.filter { $0.look == .toolbot }.count)
        #expect(Shape.gap(FloorPlan.Place.care.outline, FloorPlan.Place.charging.outline) < 2)
    }

    @Test func oneCellAndOneNameForEachZone() {
        #expect(Set(floors.map(\.cell)).count == floors.count)
        #expect(Set(floors.map(\.name)).count == floors.count)
    }

    @Test func everyoneHasOneDeskInTheirOwnDepartment() {
        let seated = FloorPlan.seats.flatMap { zone, roles in roles.compactMap { $0 }.map { (zone, $0) } }
        #expect(Set(seated.map(\.1)) == Set(Roster.all.map(\.role)))
        #expect(seated.count == 32)
        for (zone, role) in seated { #expect(FloorPlan.zone(zone).department == Roster[role]!.department) }
    }

    @Test func theDefaultMix() {
        #expect(Roster.all.count == 32)
        #expect(Roster["business-analyst"]?.look == .toolbot)
        #expect(Roster.all.filter { $0.look == .toolbot }.count <= FloorPlan.chargers(rows: 0).count)
        #expect(Set(Roster.all.map { "\($0.person.skin) \($0.person.hair) \($0.person.cut)" }).count >= 30)
    }
}

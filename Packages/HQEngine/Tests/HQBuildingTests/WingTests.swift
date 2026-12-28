import Foundation
import Testing

@testable import HQBuilding

/// Owner change 15 on the plan: the garage is the owner's alone, everything else can be reached, and items come and go.
@Suite struct WingTests {
    static let all = Set(Perk.allCases)

    private func office(_ perks: Set<Perk>, hires: Int = 0) -> Building {
        var building = Building.opening()
        building.setPerks(perks)
        for number in 0..<hires {
            let role = Roster.all[number % Roster.all.count]
            building.hire(Worker(role: role.role, id: "more-\(number)", temporary: true))
        }
        return building
    }

    /// Made once: laying the grids of a whole office takes a while without optimisation.
    static let full = made(all).ways, plain = made([]).ways
    private static func made(_ perks: Set<Perk>) -> Building {
        var building = Building.opening()
        building.setPerks(perks)
        return building
    }

    private func isInGarage(_ step: Route.Step) -> Bool {
        step.deck == .hall && step.point.x > Wing.west && step.point.y < Wing.garageEnd
    }

    @Test(arguments: [[], WingTests.all]) func everyBreakCanBeReachedAndNoWayLeadsThroughTheGarage(perks: Set<Perk>) {
        let building = office(perks, hires: 30), ways = building.ways,
            desks = building.workers.values.sorted { $0.id < $1.id }
                .filter { $0.look == .human }.map { FloorPlan.work(at: building.desk(of: $0.id)!.spot, .human) }
        for (index, rest) in FloorPlan.rests.enumerated() where rest.perk.map(perks.contains) ?? true {
            let desk = desks[index % desks.count]
            guard let route = ways.route(from: desk, to: rest.spot, .human) else {
                Issue.record("no way to \(rest.place) \(index)")
                continue
            }
            #expect(!route.steps.contains(where: isInGarage), "\(rest.place) \(index)")
            #expect(route.steps.last?.height == rest.spot.deck.height, "\(rest.place) \(index)")
            #expect(ways.route(from: rest.spot, to: desk, .human) != nil, "back from \(rest.place) \(index)")
        }
    }

    @Test func theGarageIsForTheOwnerOnly() {
        let ways = Self.full
        for look in Look.allCases {
            for car in Wing.cars {
                let beside = Spot(car.spot.point + Point(3.2, 0))
                #expect(ways.route(from: FloorPlan.inside, to: beside, look)?.steps.contains(where: isInGarage) != true)
            }
        }
        var owner = Walker(FloorPlan.wingDoors[0].spot.offset(0, -0.8))
        for _ in 0..<40 { owner.move(Point(0.1, 0.03), ways) }
        #expect(owner.point.x > Wing.west + 1.5 && owner.point.y < Wing.garageEnd)
        // Glass everywhere else, and nobody walks through a car.
        var other = Walker(Spot(Point(Wing.west - 0.6, 20)))
        other.move(Point(3, 0), ways)
        #expect(other.point.x < Wing.west)
        for car in Wing.cars { #expect(!ways.isFree(car.spot.point, .hall)) }
        #expect(
            !FloorPlan.rests.contains {
                $0.spot.deck == .hall && $0.spot.point.x > Wing.west && $0.spot.point.y < Wing.garageEnd
            })
    }

    @Test func robotsStayOutOfTheWingAndOffTheTerrace() {
        let ways = Self.full
        for rest in FloorPlan.rests.dropFirst(FloorPlan.breaks.count) where rest.spot.point.x > Wing.west {
            #expect(ways.route(from: FloorPlan.crate, to: rest.spot, .toolbot) == nil, "\(rest.place)")
        }
    }

    @Test(arguments: [[], WingTests.all]) func theOwnerGetsToEveryPlace(perks: Set<Perk>) {
        let building = office(perks), ways = building.ways, places = building.destinations()
        #expect(Set(places.map(\.id)).count == places.count && Set(places.map(\.name)).count == places.count)
        for place in places { #expect(ways.isFree(place.spot.point, place.spot.deck), "\(place.name)") }
        #expect(places.contains { $0.name == "Garage" } && places.contains { $0.name == "Gym" })
        #expect(places.contains { $0.name == "Roof terrace" } == perks.contains(.terrace))
    }

    @Test func straightStairsAreClimbedAndCameDownAgain() {
        let ways = Self.full
        for island in [Ways.Island.wing, .upper] {
            let stair = Ways.flight(island)!
            var walker = Walker(Spot(stair.before))
            func head(_ goal: Point) {
                for _ in 0..<300 where walker.point.distance(to: goal) > 0.08 {
                    let way = goal - walker.point, before = walker.height
                    walker.move(way * (min(0.05, way.length) / way.length), ways)
                    #expect(abs(walker.height - before) < 0.06)
                }
            }
            head(stair.after)
            #expect(walker.footing == .floor(.gallery), "\(island) \(walker)")
            head(stair.before)
            #expect(walker.footing == .floor(.hall), "\(island) \(walker)")
        }
        // Without the second floor there is no stair to nowhere.
        let plain = Self.plain
        var walker = Walker(Spot(Ways.flight(.upper)!.before))
        walker.move(Point(-2, 0), plain)
        #expect(walker.footing == .floor(.hall) && walker.point.x < 21.3)
    }

    @Test func theTerraceIsOnTheRoofOverTheBackMezzanine() throws {
        let box = Wing.terrace, shaft = FloorPlan.Place.lift.box
        #expect(box.left > FloorPlan.west && box.right < FloorPlan.east && box.far < FloorPlan.long)
        #expect(box.near < shaft.near && box.far > shaft.far && box.left < shaft.left && box.right > shaft.right)
        #expect(Deck.roof.height > FloorPlan.peak && Deck.roof.height < FloorPlan.top)
        // A colleague is seen in the lift all the way, straight up.
        let route = try #require(
            Self.full.route(from: FloorPlan.welcome, to: Spot(Wing.liftDoor, deck: .roof), .human))
        let ride = try #require(route.steps.first { $0.kind == .lift })
        #expect(ride.point == FloorPlan.Place.lift.center && ride.height == Deck.roof.height)
    }

    /// The sky stays open over the terrace, and the lift still reaches a floor above the hall.
    @Test func aFurtherFloorStopsBeforeTheTerrace() {
        #expect(!Ways.onLevel(Wing.terrace.center, 0.24, [.terrace]))
        #expect(Ways.onLevel(Wing.terrace.center, 0.24, []))
        #expect(Ways.onLevel(FloorPlan.Place.lift.center, 0.24, [.terrace]))
        #expect(Ways.onLevel(Point(0.5, 51.2), 0.24, [.terrace]))
    }

    @Test func theLiftGoesToTheRoof() {
        let ways = Self.full
        var walker = Walker(Spot(FloorPlan.Place.lift.center))
        walker.ride(to: .roof)
        #expect(walker.isInLift && walker.point == FloorPlan.Place.lift.center && walker.height == Deck.roof.height)
        walker.move(Point(0, 2.4), ways, .init(lift: Deck.roof.height))
        #expect(!walker.isInLift && walker.deck == .roof)
        for _ in 0..<40 { walker.move(Point(1, 0.4), ways) }
        #expect(walker.point.x < Wing.terrace.right && walker.point.y < Wing.terrace.far)
    }

    @Test func theSlideEndsOnFreeFloor() {
        let ways = Self.full
        #expect(ways.isFree(Wing.slideEnd.point, .hall))
        #expect(abs(Wing.ride[0].height - FloorPlan.deck) < 0.1 && Wing.ride.last!.height < 0.5)
        var walker = Walker(Spot(Point(38.4, 34.4), deck: .gallery))
        for _ in 0..<30 where !Wing.isOnSlide(walker.point, walker.deck) { walker.move(Point(-0.1, 0), ways) }
        #expect(Wing.isOnSlide(walker.point, walker.deck))
        var plain = Walker(Spot(Point(38.4, 34.4), deck: .gallery))
        for _ in 0..<30 { plain.move(Point(-0.1, 0), Self.plain) }
        #expect(!Wing.isOnSlide(plain.point, plain.deck))
    }

    // MARK: Everything, unless it is switched off (owner change 18)

    private func reopened(_ building: Building, _ change: (inout [String: Any]) -> Void = { _ in }) throws -> Building {
        let data = try JSONEncoder().encode(building)
        var saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        change(&saved)
        return try JSONDecoder().decode(Building.self, from: JSONSerialization.data(withJSONObject: saved))
    }

    @Test func aNewOfficeHasEverything() {
        #expect(Building().perks == Self.all && Building.opening().perks == Self.all)
        #expect(Building.opening().extras.contains { $0.id == Building.upper })
        #expect(Wing.tape(Building().perks).isEmpty, "no place is kept for something that comes later")
        let listed = Perk.Group.allCases.flatMap(\.perks)
        #expect(listed.count == Perk.allCases.count && Set(listed) == Self.all, "each is on the page once")
    }

    @Test(arguments: [[], ["pool", "machines"]]) func anOfficeWithLevelsOpensWithEverything(had: [String]) throws {
        let building = office([], hires: 5)
        let opened = try reopened(building) { saved in
            saved["off"] = nil
            saved["perks"] = had
        }
        #expect(opened.perks == Self.all && opened.workers == building.workers)
        #expect(opened.extras.filter { $0.id == Building.upper }.count == 1)
        #expect(building.workers.keys.allSatisfy { opened.desk(of: $0) == building.desk(of: $0) }, "nobody moves")
    }

    @Test func whatIsSwitchedOffStaysOffAndComesBack() throws {
        var building = office(Self.all.subtracting([.pool, .upperFloor]), hires: 5)
        #expect(try reopened(building) == building)
        #expect(
            try reopened(building) { $0["off"] = ["pool", "something newer"] }.perks == Self.all.subtracting([.pool]))
        building.setPerks(Self.all)
        #expect(try reopened(building).perks == Self.all)
    }

    @Test func theSecondFloorIsForPeopleAndNobodyLosesADeskWithIt() {
        var building = office(Self.all, hires: 38)
        #expect(building.workers.count >= 60)
        let above = building.seats[Building.upper]?.compactMap { $0 } ?? []
        #expect(!above.isEmpty)
        #expect(above.allSatisfy { building.workers[$0]?.look == .human })
        #expect(building.workers.keys.allSatisfy { building.desk(of: $0) != nil })
        let ways = building.ways
        for id in above {
            let desk = FloorPlan.work(at: building.desk(of: id)!.spot, .human)
            #expect(ways.route(from: FloorPlan.inside, to: desk, .human) != nil)
        }
        // A robot can't stay there.
        building.setLook(.toolbot, for: above[0])
        #expect(building.desk(of: above[0]).map { $0.zone != Building.upper } == true)
        let staff = building.workers
        building.setPerks(Self.all.subtracting([.upperFloor]))
        #expect(building.workers == staff && building.seats[Building.upper] == nil)
        #expect(building.workers.keys.allSatisfy { building.desk(of: $0) != nil })
        let taken = building.seats.values.flatMap { $0 }.compactMap { $0 }
        #expect(taken.count == Set(taken).count && taken.count == staff.count)
    }

    @Test func aSwitchedOffItemTakesItsThingsAndPlacesAway() {
        for perk in Perk.allCases {
            let without = Self.all.subtracting([perk])
            #expect(!Wing.things(without).contains { $0.perk == perk })
            let orders = [FloorPlan.Rest.Kind?.some(.quiet), .active, .nap, nil].flatMap {
                FloorPlan.order(without, $0)
            }
            #expect(!orders.contains { FloorPlan.rests[$0].perk == perk })
        }
    }
}

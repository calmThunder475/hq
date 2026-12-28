import Foundation
import Testing

@testable import HQBuilding

/// Owner change 14 on the plan: every place can be walked to, and nobody walks into anything.
@Suite struct WalkerTests {
    static let opening = Building.opening()

    private func grown() -> Building {
        var building = Building.opening()
        building.rules = GrowthRules(first: .levels)
        for number in 0..<48 {
            let role = Roster.all[number % Roster.all.count]
            building.hire(Worker(role: role.role, id: "more-\(number)", temporary: true))
        }
        return building
    }

    @Test func everyPlaceHasItsNameAndFreeFloor() {
        for building in [Self.opening, grown()] {
            let ways = building.ways, all = building.destinations()
            #expect(Set(all.map(\.id)).count == all.count && Set(all.map(\.name)).count == all.count)
            for place in all {
                #expect(ways.isFree(place.spot.point, place.spot.deck), "\(place.name) is on something")
                // On foot from the door: the way exists, over the stair or with the lift.
                // The garage has no way for employees; the owner's is tested with the wing.
                let isWalked = ways.route(from: FloorPlan.inside, to: place.spot, .human) != nil
                #expect(isWalked == (place.id != "wing-garage"), "\(place.name)")
            }
            #expect(all.filter { $0.worker != nil }.count == building.workers.count)
            #expect(all.filter { $0.group == .floors }.count == 4 + building.levels.count)
        }
    }

    @Test(arguments: 0..<24) func nobodyWalksIntoAnything(seed: Int) {
        var numbers = SeededNumbers(seed: UInt64(seed) + 1)
        let building = seed.isMultiple(of: 3) ? grown() : Self.opening, ways = building.ways
        let others = building.workers.values.compactMap { worker in
            building.desk(of: worker.id).map { FloorPlan.work(at: $0.spot, worker.look) }
        }
        var walker = Walker(FloorPlan.inside)
        for _ in 0..<700 {
            let way = Point.at(.random(in: 0..<360, using: &numbers), .random(in: 0...3, using: &numbers))
            let before = walker
            walker.move(way, ways, .init(others: others.filter { $0.deck == walker.deck }.map(\.point)))
            #expect(walker.point.distance(to: before.point) <= way.length + 1e-6)
            if case .floor(let deck) = walker.footing, walker.point.distance(to: FloorPlan.stair) > 3.85 {
                #expect(ways.isFree(walker.point, deck, room: Walker.room - 0.001))
            }
            #expect(others.allSatisfy { $0.deck != walker.deck || $0.point.distance(to: walker.point) > 0.49 })
        }
    }

    @Test func theStairIsClimbedByWalkingOntoIt() {
        let ways = Self.opening.ways
        var walker = Walker(Spot(Ways.stairFoot)), highest = 0.0
        func head(for point: Point) {
            for _ in 0..<400 where walker.point.distance(to: point) > 0.12 {
                let way = point - walker.point, before = walker.height
                walker.move(way * (0.05 / way.length), ways)
                #expect(abs(walker.height - before) < 0.1)
                highest = max(highest, walker.height)
            }
        }
        let steps = Ways.spiral.map(\.point)
        head(for: FloorPlan.stair + .at(332, 2.7))
        steps.forEach(head)
        head(for: Ways.stairTop + Point(0, 1))
        #expect(
            walker.footing == .floor(.gallery) && walker.height == FloorPlan.deck,
            "\(walker) \(walker.point - FloorPlan.stair)")
        steps.reversed().forEach(head)
        head(for: FloorPlan.stair + .at(332, 2.7))
        head(for: Ways.stairFoot)
        #expect(walker.footing == .floor(.hall) && walker.height == 0 && highest == FloorPlan.deck)
    }

    @Test func theLiftReachesEveryFloor() {
        let building = grown(), ways = building.ways, shaft = FloorPlan.Place.lift.center
        #expect(!building.levels.isEmpty)
        for deck in [Deck.hall, .gallery] + building.levels {
            var walker = Walker(Spot(shaft + Point(0, -1.7)))
            walker.move(Point(0, 1.7), ways, .init(lift: 14))
            #expect(!walker.isInLift, "the platform isn't there")
            walker.move(Point(0, 1.7), ways)
            #expect(walker.isInLift)
            walker.ride(to: deck)
            #expect(walker.height == deck.height)
            // A further floor ends before the roof terrace, so there the way out is on the hall's side.
            walker.move(Point(0, deck == .gallery ? 2 : -2), ways, .init(lift: deck.height))
            #expect(!walker.isInLift && walker.deck == deck)
        }
    }

    @Test func roomsAreEnteredThroughTheirDoors() {
        let building = Self.opening, ways = building.ways
        #expect(building.doors.count == 5 + 5 + 2 + 3 + 5, "with the phone booth row, the podcast and the karaoke")
        for door in building.doors where !FloorPlan.wingDoors.contains(door) {
            var walker = Walker(door.spot.offset(0, -0.4))
            walker.move(Point(0, 0.85).turned(door.spot.facing), ways)
            #expect(building.room(at: walker.point, walker.deck) == door, "\(door.spot) \(walker.point)")
            walker.move(Point(0, -0.85).turned(door.spot.facing), ways)
            #expect(building.room(at: walker.point, walker.deck) == nil)
        }
    }

    @Test func aPlaceIsCalledByItsName() {
        let building = Self.opening
        let build = FloorPlan.zone("build").cell.center
        #expect(building.place(at: build, .hall) == ("Engineering: build and DevOps", true))
        #expect(building.place(at: FloorPlan.Place.meeting.center, .gallery) == ("Meeting room", true))
    }
}

struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

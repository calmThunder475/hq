import Foundation
import Testing

@testable import HQBuilding

/// A generator that always gives the same numbers, so a failure can be run again.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

struct BuildingTests {
    private let start = Date(timeIntervalSince1970: 1_766_000_000)

    private func check(_ building: Building) {
        let seated = building.seats.values.flatMap { $0.compactMap { $0 } }
        #expect(Set(seated).count == seated.count)
        #expect(Set(seated) == Set(building.workers.keys))
        for (zone, taken) in building.seats {
            for (seat, id) in taken.enumerated() {
                let worker = id.flatMap { building.workers[$0] }
                if let worker { #expect(building.department(of: zone) == worker.department) }
                let fixture = building.fixture(zone, seat)
                #expect(fixture == (worker.map { $0.look == .human ? .chair : .dock } ?? .none))
            }
        }
        #expect(Set(building.extras.map(\.cell)).count == building.extras.count)
        #expect(
            Set(building.extras.map(\.cell)).isDisjoint(with: FloorPlan.zones.filter { $0.id != "spare" }.map(\.cell)))
        #expect(building.extras.first?.id == "spare")
        #expect(-building.front + FloorPlan.long <= FloorPlan.long * building.rules.maximumLength)
    }

    @Test func theOfficeOpensAsInThePictures() {
        let building = Building.opening()
        for (zone, roles) in FloorPlan.seats { #expect(building.seats[zone] == roles) }
        #expect(building.rows == 0 && building.levels.isEmpty && building.spare?.id == "spare")
    }

    @Test(arguments: 1...12) func randomHiresAndLeavers(seed: Int) {
        var random = Seeded(seed), building = Building.opening(), temps: [String] = [], now = start
        building.rules = GrowthRules(first: seed % 3 == 0 ? .levels : .area, maximumLength: seed % 2 == 0 ? 1.5 : 2)
        for step in 0..<220 {
            now += Double.random(in: 0...90_000, using: &random)
            if temps.isEmpty || Int.random(in: 0..<100, using: &random) < (step < 120 ? 70 : 25) {
                let role = Roster.all.filter { $0.department != .leadership }.randomElement(using: &random)!
                let id = "\(role.role)-\(step)"
                building.hire(
                    Worker(role: role.role, id: id, look: Look.allCases.randomElement(using: &random)!, temporary: true)
                )
                temps.append(id)
            } else {
                building.release(temps.remove(at: Int.random(in: 0..<temps.count, using: &random)), now: now)
            }
            if step % 7 == 0 { building.tidy(now: now) }
            check(building)
        }
        for id in temps { building.release(id, now: now) }
        building.tidy(now: now + 8 * 86_400)
        #expect(
            building
                == {
                    var finish = Building.opening(); finish.rules = building.rules; return finish
                }())
    }

    @Test func theSpareBayFirstThenALongerHallThenALevel() {
        var building = Building.opening(), kinds: [String] = []
        for index in 0..<150 {
            for change in building.hire(Worker(role: "frontend_developer", id: "temp\(index)", temporary: true)) {
                switch change {
                case .desksLowered(let zone): kinds.append("desks \(zone)")
                case .bayBuilt(let row): kinds.append("bay \(row)")
                case .levelBuilt(let deck): kinds.append("level \(deck.rawValue)")
                default: break
                }
            }
        }
        #expect(Array(kinds.prefix(4)) == ["desks spare", "bay 1", "desks bay1-0", "desks bay1-2"])
        #expect(kinds.contains("bay 4") && !kinds.contains("bay 5"))
        #expect(kinds.firstIndex(of: "level 2")! > kinds.firstIndex(of: "bay 4")!)
    }

    @Test func anEmptyBayGoesDarkIsReusedFirstAndGoesAfterAWeek() {
        var building = Building.opening()
        var temps: [String] = []
        while building.rows == 0 {
            temps.append("t\(temps.count)")
            building.hire(Worker(role: "ml_engineer", id: temps.last!, temporary: true))
        }
        #expect(building.release(temps.removeLast(), now: start) == [.dimmed(zone: "bay1-0")])
        #expect(building.isDark("bay1-0"))
        #expect(building.tidy(now: start + 6.9 * 86_400).isEmpty)
        var other = building
        other.release(temps[0], now: start)
        #expect(
            !other.hire(Worker(role: "strategy", id: "s", temporary: true)).contains {
                if case .bayBuilt = $0 { true } else { false }
            })
        #expect(building.tidy(now: start + 7 * 86_400) == [.removed(zone: "bay1-0"), .bayRemoved(row: 1)])
        #expect(building.rows == 0)
    }

    @Test func changingTheLookOnlySwapsTheFixture() {
        var building = Building.opening()
        let desk = building.desk(of: "tech_lead")!
        #expect(building.fixture(desk.zone, desk.seat) == .chair)
        building.setLook(.toolbot, for: "tech_lead")
        #expect(building.fixture(desk.zone, desk.seat) == .dock)
        #expect(building.desk(of: "tech_lead") == desk)
        building.setLook(.human, for: "tech_lead")
        #expect(building == Building.opening())
    }

    @Test func aBuildingFromAnOlderPlanMovesInWithEveryonesLook() {
        var old = Building.opening()
        old.rules = GrowthRules(first: .levels)
        old.setLook(.toolbot, for: "ceo")
        for index in 0..<20 { old.hire(Worker(role: "qa_engineer", id: "q\(index)", temporary: true)) }
        let next = old.movedIn()
        #expect(next.workers == old.workers && next.rules == old.rules)
        #expect(next.workers.keys.allSatisfy { next.desk(of: $0) != nil })
    }

    @Test func itSurvivesBeingSaved() throws {
        var building = Building.opening()
        for index in 0..<30 { building.hire(Worker(role: "qa_engineer", id: "q\(index)", temporary: true)) }
        #expect(try JSONDecoder().decode(Building.self, from: JSONEncoder().encode(building)) == building)
    }
}

struct WaysTests {
    private func grown(_ hires: Int, seed: Int = 1) -> Building {
        var building = Building.opening(), random = Seeded(seed)
        for index in 0..<hires {
            building.hire(
                Worker(
                    role: Roster.all.randomElement(using: &random)!.role, id: "t\(index)",
                    look: Look.allCases.randomElement(using: &random)!, temporary: true))
        }
        return building
    }

    /// Every way is at the size it was planned: no furniture is walked through.
    private func check(_ route: Route?, _ look: Look, _ what: String, _ solid: [Shape]) {
        guard let route else { Issue.record("no way: \(what)"); return }
        #expect(
            !route.uses(look == .human ? .lift : .stair) || route.steps.contains { $0.deck.rawValue > 1 }, "\(what)")
        for (index, (begin, finish)) in zip(route.steps, route.steps.dropFirst()).enumerated()
        where finish.kind == .floor && begin.deck == .hall && finish.deck == .hall {
            let last = index < 2 || index > route.steps.count - 4  // getting up from a sofa crosses its edge
            guard !last, begin.kind == .floor else { continue }
            for part in 0...8 {
                let place = begin.point.toward(finish.point, Double(part) / 8)
                #expect(!solid.contains { $0.covers(place, margin: 0.05) }, "\(what) through something at \(place)")
            }
        }
    }

    @Test(arguments: [0, 25, 70, 130]) func everyoneCanReachEverything(hires: Int) {
        let building = grown(hires), ways = building.ways, solid = Ways.hall(building)
        for look in Look.allCases {
            let rest = look == .human ? FloorPlan.breaks.map(\.spot) : FloorPlan.chargers(rows: building.rows)
            let goals =
                [
                    FloorPlan.inside, FloorPlan.waiting(0), FloorPlan.waiting(5), FloorPlan.crate,
                    FloorPlan.trainingSeat(look),
                ] + FloorPlan.meetingSeats(look) + rest
            let desks = building.workers.values.filter { $0.look == look }.sorted { $0.id < $1.id }
            for (index, worker) in desks.enumerated() {
                let desk = building.desk(of: worker.id)!, work = FloorPlan.work(at: desk.spot, look)
                check(
                    ways.route(from: work, to: goals[index % goals.count], look), look,
                    "\(worker.id) at \(desk.zone) to goal \(index % goals.count)", solid)
                check(
                    ways.route(from: goals[(index * 7 + 3) % goals.count], to: work, look), look,
                    "goal to \(worker.id) at \(desk.zone)", solid)
            }
            for (index, goal) in goals.enumerated() {
                check(ways.route(from: FloorPlan.greeter, to: goal, look), look, "unpacking to goal \(index)", solid)
            }
        }
    }

    @Test func robotsKeepToTheLane() {
        let building = Building.opening(), ways = building.ways
        for worker in building.workers.values where worker.look == .toolbot {
            let work = FloorPlan.work(at: building.desk(of: worker.id)!.spot, .toolbot)
            for goal in [FloorPlan.waiting(0), FloorPlan.chargers(rows: 0)[4], FloorPlan.meetingSeats(.toolbot)[1]] {
                let route = ways.route(from: work, to: goal, .toolbot)!
                #expect(route.uses(.lane), "\(worker.id)")
                // Off the lane only at the two ends: from the desk to it, and from it to the goal.
                let kinds = route.steps.filter { $0.deck == .hall }.map(\.kind)
                let first = kinds.firstIndex(of: .lane)!, last = kinds.lastIndex(of: .lane)!
                #expect(kinds[first...last].allSatisfy { $0 == .lane })
                let lead = route.steps[...first],
                    far = zip(lead, lead.dropFirst()).reduce(0) { $0 + $1.0.point.distance(to: $1.1.point) }
                // Its own floor is 9.2 m wide, and the desk may be on the far side.
                #expect(far < 11, "\(worker.id) leaves the lane for \(far) m")
            }
        }
    }

    @Test func peopleTakeTheStairAndRobotsTheLift() {
        let building = Building.opening(), ways = building.ways
        for look in Look.allCases {
            let desk = building.desk(of: look == .human ? "product_manager" : "qa_engineer")!
            let route = ways.route(
                from: FloorPlan.work(at: desk.spot, look), to: FloorPlan.meetingSeats(look)[0], look)!
            #expect(route.uses(.stair) == (look == .human))
            #expect(route.uses(.lift) == (look == .toolbot))
            #expect(route.steps.last?.height == FloorPlan.deck)
        }
    }
}

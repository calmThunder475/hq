import Foundation
import Testing

@testable import HQBuilding

struct OfficeDayTests {
    let now = Date(timeIntervalSince1970: 1_766_000_000)
    let staff = Roster.all.map { Worker(role: $0.role) }

    private func random(_ seed: Int) -> OfficeScene {
        var random = Seeded(seed), scene = OfficeScene()
        for number in 0..<Int.random(in: 0...12, using: &random) {
            let worker = staff.randomElement(using: &random)!.id
            let state = OfficeScene.Job.State.allCases.randomElement(using: &random)!
            scene.jobs.append(
                .init(goal: "goal", task: "t\(number)", title: "", worker: worker, state: state, since: now))
            if state == .working, Bool.random(using: &random) {
                scene.runs.append(
                    .init(
                        id: "run\(number)", goal: "goal", task: "t\(number)", worker: worker,
                        activity: OfficeScene.Activity.allCases.randomElement(using: &random)!,
                        heard: now - Double.random(in: 0...60, using: &random),
                        toolRunning: Bool.random(using: &random),
                        status: OfficeScene.Run.Status.allCases.randomElement(using: &random)!,
                        recorded: Bool.random(using: &random)))
            }
            if state == .waiting {
                let kind = OfficeScene.Parcel.Kind.allCases.randomElement(using: &random)!
                scene.parcels.append(.init(id: "item\(number)", kind: kind, goal: "goal", worker: worker, title: ""))
            }
        }
        scene.paused = Bool.random(using: &random)
        return scene
    }

    @Test(arguments: 1...60) func everythingFollowsFromWhatIsGoingOn(seed: Int) {
        var day = OfficeDay()
        for round in 0..<8 {
            let scene = random(seed * 100 + round), evening = (seed + round) % 2 == 0
            let doing = day.update(scene, staff, evening: evening, now: now).doing
            #expect(doing.count == staff.count)
            for worker in staff {
                let mine = doing[worker.id]!, jobs = scene.jobs.filter { $0.worker == worker.id }
                let runs = scene.runs.filter { $0.worker == worker.id }
                // No idle moment for anyone with a task, a planned one included.
                #expect(!mine.mayIdle || jobs.isEmpty)
                // Nobody works without a live run, whatever the task's state says.
                let works = [.type, .read, .think].contains(mine.action)
                #expect(!works || !runs.isEmpty)
                if let run = runs.max(by: { $0.heard < $1.heard }), runs.count == 1 {
                    let fresh = run.toolRunning || now.timeIntervalSince(run.heard) <= OfficeDay.quiet
                    let wanted: Doing.Action =
                        switch run.activity {
                        case .reading: .read
                        case .typing: .type
                        case .thinking: .think
                        }
                    #expect(mine.action == (fresh ? wanted : .still))
                    #expect(mine.place == .desk)
                }
                if runs.isEmpty, scene.parcels.contains(where: { $0.worker == worker.id }) {
                    #expect(mine.action == .wait && mine.mark == .waiting && mine.parcel != nil)
                }
                if mine.mayIdle, worker.look == .toolbot {
                    if case .charging = mine.place {} else { Issue.record("\(mine)") }
                }
                if mine.mayIdle, worker.look == .human {
                    if case .rest = mine.place { #expect(!evening) } else { #expect(mine.place == .home && evening) }
                }
            }
            // Nobody shares a place.
            let shared = staff.filter { ![.desk, .home].contains(doing[$0.id]!.place) }
                .map { "\(doing[$0.id]!.place) \($0.look)" }
            #expect(Set(shared).count == shared.count)
            #expect(scene.lights.count == scene.runs.filter { !$0.recorded }.count)
            #expect(scene.shelf.parcels.count + scene.shelf.more == scene.parcels.count)
        }
    }

    @Test func pausedMeansNobodyWorks() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.jobs = [.init(goal: "goal", task: "t1", title: "", worker: "tech_lead", state: .working, since: now)]
        scene.paused = true
        #expect(day.update(scene, staff, evening: false, now: now).doing["tech_lead"]?.action == .sitBack)
        #expect(scene.lights.isEmpty)
    }

    @Test func aWaiterGoesToTheOutboxAndBack() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.jobs = [
            .init(goal: "goal", task: "t1", title: "", worker: "backend_developer", state: .waiting, since: now)
        ]
        scene.parcels = [
            .init(id: "a1", kind: .heldCall, goal: "goal", worker: "backend_developer", title: "npm install")
        ]
        let waits = day.update(scene, staff, evening: false, now: now).doing["backend_developer"]!
        #expect(waits == Doing(.outbox(0), .wait, mark: .waiting, parcel: "a1"))
        scene.parcels = []
        scene.jobs[0].state = .working
        #expect(day.update(scene, staff, evening: false, now: now).doing["backend_developer"]?.place == .desk)
    }

    @Test func qaComesToAnErrorOnlyWhenFree() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.jobs = [.init(goal: "goal", task: "t1", title: "", worker: "ml_engineer", state: .stuck, since: now)]
        scene.mishaps = [.init(id: "e1", worker: "ml_engineer", date: now)]
        #expect(
            day.update(scene, staff, evening: false, now: now).doing["qa_engineer"]?.place == .visiting("ml_engineer"))
        scene.jobs.append(
            .init(goal: "goal", task: "t2", title: "", worker: "qa_engineer", state: .planned, since: now))
        #expect(
            day.update(scene, staff, evening: false, now: now).doing["qa_engineer"]?.place != .visiting("ml_engineer"))
        scene.jobs.removeLast()
        let later = now + OfficeDay.visit + 1
        #expect(
            day.update(scene, staff, evening: false, now: later).doing["qa_engineer"]?.place != .visiting("ml_engineer")
        )
    }

    @Test func eachThingHappensOnceAndNeverAgainAfterARelaunch() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.shipped = [.init(id: "old", title: "Old", date: now, workers: ["ceo"])]
        #expect(day.update(scene, staff, evening: false, now: now).moments.isEmpty)
        scene.shipped.append(.init(id: "new", title: "New", date: now, workers: ["tech_lead", "ceo", "qa_engineer"]))
        scene.handovers = [
            .init(id: "h1", from: "tech_lead", next: "qa_engineer"), .init(id: "h2", from: "ceo", next: "ceo"),
        ]
        scene.mishaps = [.init(id: "e1", worker: "intern", date: now)]
        let moments = day.update(scene, staff, evening: false, now: now).moments
        #expect(
            Set(moments) == [
                .shipped(goal: "new", celebrating: ["tech_lead", "qa_engineer"]),
                .handover(from: "tech_lead", next: "qa_engineer"),
                .mishap(worker: "intern"),
            ])
        #expect(moments.count == 3)
        #expect(day.update(scene, staff, evening: false, now: now).moments.isEmpty)
        var again = OfficeDay()
        #expect(again.update(scene, staff, evening: false, now: now).moments.isEmpty)
        #expect(scene.wall.count == 2)
    }

    @Test func aTraineeComesOutWithABadge() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.training = ["intern"]
        #expect(day.update(scene, staff, evening: false, now: now).doing["intern"]?.place == .training(0))
        scene.training = []
        #expect(day.update(scene, staff, evening: false, now: now).moments == [.trained("intern")])
    }

    @Test func peopleSitOnOneSideOfTheTableAndRobotsOnTheOther() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.meetings = [.init(id: "m1", workers: ["tech_lead", "qa_engineer", "product_manager"])]
        let doing = day.update(scene, staff, evening: false, now: now).doing
        #expect(Set(["tech_lead", "product_manager"].map { doing[$0]!.place }) == [.meeting(0), .meeting(1)])
        #expect(doing["qa_engineer"]?.place == .meeting(0))
    }

    @Test func oneBadgeAZoneWithOneCount() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.jobs = [.init(goal: "goal", task: "t1", title: "", worker: "tech_lead", state: .working, since: now)]
        scene.parcels = [.init(id: "a1", kind: .question, goal: "goal", worker: "backend_developer", title: "")]
        let building = Building.opening(), doing = day.update(scene, staff, evening: false, now: now).doing
        let badges = ZoneBadge.all(building, doing)
        #expect(Set(badges.map(\.id)).count == badges.count)
        #expect(badges.first { $0.id == "build" } == ZoneBadge(id: "build", busy: 2, waiting: 1))
        #expect(badges.filter { $0.busy > 0 }.count == 1)
    }

    @Test func theEveningIsTheOwners() {
        var calendar = Calendar(identifier: .gregorian)
        for zone in ["Asia/Kolkata", "America/Los_Angeles", "Pacific/Auckland"] {
            calendar.timeZone = TimeZone(identifier: zone)!
            func date(_ hour: Int) -> Date {
                calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: hour))!
            }
            let hours = OfficeHours()
            #expect(!hours.isEvening(date(8), calendar) && !hours.isEvening(date(18), calendar))
            #expect(hours.isEvening(date(19), calendar) && hours.isEvening(date(2), calendar))
            #expect(Daylight(date(9), calendar).toSun.east > 0.3 && Daylight(date(17), calendar).toSun.east < -0.3)
            #expect(Daylight(date(12), calendar).day == 1 && Daylight(date(23), calendar).day == 0)
            #expect(Daylight(date(8), calendar).golden > 0.5 && Daylight(date(12), calendar).golden == 0)
        }
    }
}

struct CrowdTests {
    let now = Date(timeIntervalSince1970: 1_766_000_000)

    private struct Office { var crowd: Crowd, day: OfficeDay, staff: [Worker] }
    private func office(_ scene: OfficeScene = OfficeScene(), evening: Bool = false) -> Office {
        let building = Building.opening(), staff = building.workers.values.sorted { $0.id < $1.id }
        var crowd = Crowd(building), day = OfficeDay()
        crowd.direct(day.update(scene, staff, evening: evening, now: now).doing)
        return Office(crowd: crowd, day: day, staff: staff)
    }

    /// Runs until nobody moves; returns the seconds it took.
    @discardableResult private func settle(_ crowd: inout Crowd, watch: (Crowd) -> Void = { _ in }) -> Double {
        var passed = 0.0
        repeat {
            crowd.step(1 / 20)
            passed += 1 / 20
            watch(crowd)
        } while !crowd.isStill && passed < 180
        #expect(crowd.isStill)
        return passed
    }

    @Test func everyoneStartsWhereTheyBelong() {
        let crowd = office().crowd
        #expect(crowd.isStill)
        for figure in crowd.figures.values {
            let breaks = FloorPlan.rests.map(\.spot), docks = FloorPlan.chargers(rows: 0)
            #expect(figure.look == .human ? breaks.contains(figure.spot) : docks.contains(figure.spot))
        }
    }

    @Test func aRobotCarriesTheItemToTheOutboxAndComesBack() {
        let start = office()
        var crowd = start.crowd; var day = start.day; let staff = start.staff; var scene = OfficeScene()
        scene.parcels = [.init(id: "a1", kind: .heldCall, goal: "goal", worker: "qa_engineer", title: "")]
        crowd.direct(day.update(scene, staff, evening: false, now: now).doing)
        settle(&crowd) { crowd in
            #expect(crowd.figures["qa_engineer"]?.load == .parcel("a1") || crowd.figures["qa_engineer"]!.settled > 0)
        }
        #expect(crowd.figures["qa_engineer"]?.spot == FloorPlan.waiting(0))
        #expect(crowd.figures["qa_engineer"]?.load == .parcel("a1"))
        scene.parcels = []
        scene.jobs = [.init(goal: "goal", task: "t1", title: "", worker: "qa_engineer", state: .working, since: now)]
        crowd.direct(day.update(scene, staff, evening: false, now: now).doing)
        settle(&crowd)
        #expect(
            crowd.figures["qa_engineer"]?.spot
                == FloorPlan.work(at: crowd.building.desk(of: "qa_engineer")!.spot, .toolbot))
        #expect(crowd.figures["qa_engineer"]?.load == nil)
    }

    @Test func aHandoverGoesFromDeskToDesk() {
        let start = office()
        var crowd = start.crowd
        let goal = FloorPlan.beside(crowd.building.desk(of: "backend_developer")!.spot)
        crowd.play(.handover(from: "tech_lead", next: "backend_developer"))
        var visited = false
        settle(&crowd) { crowd in
            let figure = crowd.figures["tech_lead"]!
            if figure.spot == goal, figure.gesture == .handOver { visited = figure.load == .work }
        }
        #expect(visited)
        #expect(FloorPlan.rests.map(\.spot).contains(crowd.figures["tech_lead"]!.spot))
    }

    @Test func atNightPeopleGoHomeAndComeBack() {
        let start = office()
        var crowd = start.crowd; var day = start.day; let staff = start.staff; var scene = OfficeScene()
        scene.jobs = [.init(goal: "goal", task: "t1", title: "", worker: "tech_lead", state: .working, since: now)]
        crowd.direct(day.update(scene, staff, evening: true, now: now).doing)
        settle(&crowd)
        for figure in crowd.figures.values {
            let stays = figure.look == .toolbot || figure.id == "tech_lead"
            #expect(figure.presence == (stays ? 1 : 0), "\(figure.id)")
        }
        crowd.direct(day.update(scene, staff, evening: false, now: now).doing)
        settle(&crowd)
        #expect(crowd.figures.values.allSatisfy { $0.presence == 1 })
    }

    @Test func newHiresArriveTheirOwnWay() {
        let start = office()
        var crowd = start.crowd; var day = start.day; var building = Building.opening()
        building.hire(Worker(role: "strategy", id: "strategy-2", temporary: true))
        building.hire(Worker(role: "intern", id: "intern-2", temporary: true))
        crowd.rebuild(building)
        let staff = building.workers.values.sorted { $0.id < $1.id }
        crowd.direct(day.update(OfficeScene(), staff, evening: false, now: now).doing, arriving: true)
        #expect(crowd.figures["strategy-2"]?.spot == FloorPlan.outside)
        #expect(crowd.figures["intern-2"]?.spot == FloorPlan.crate)
        settle(&crowd)
        crowd.direct(day.update(OfficeScene(), staff.filter { !$0.temporary }, evening: false, now: now).doing)
        settle(&crowd)
        #expect(crowd.figures["strategy-2"] == nil && crowd.figures["intern-2"] == nil)
    }

    @Test func withReduceMotionNobodyIsDrawnOnTheWay() {
        let start = office()
        var crowd = start.crowd; var day = start.day; let staff = start.staff; var scene = OfficeScene()
        scene.meetings = [.init(id: "m1", workers: ["tech_lead", "qa_engineer", "product_manager"])]
        var moving = crowd
        crowd.reducesMotion = true
        let before = crowd.figures.mapValues(\.spot), doing = day.update(scene, staff, evening: false, now: now).doing
        crowd.direct(doing)
        moving.direct(doing)
        let took = settle(&crowd) { crowd in
            for figure in crowd.figures.values {
                #expect(figure.spot == before[figure.id] || figure.spot == figure.target)
            }
        }
        #expect(took < 1)
        settle(&moving)
        #expect(crowd.figures.mapValues(\.spot) == moving.figures.mapValues(\.spot))
    }

    @Test func robotsGiveWayToPeopleOnACrossing() {
        let start = office()
        var crowd = start.crowd; var day = start.day; let staff = start.staff
        var scene = OfficeScene(), close = 10.0
        scene.parcels = ["tech_lead", "product_manager", "strategy", "qa_engineer", "backend_developer", "ml_engineer"]
            .map { .init(id: $0, kind: .question, goal: "goal", worker: $0, title: "") }
        crowd.direct(day.update(scene, staff, evening: false, now: now).doing)
        settle(&crowd) { crowd in
            let moving = crowd.figures.values.filter { $0.route != nil && $0.settled <= 0 }
            for robot in moving where robot.look == .toolbot && robot.isMoving {
                for person in moving where person.look == .human && person.spot.deck == robot.spot.deck {
                    let way = (person.spot.point - robot.spot.point).turned(-robot.spot.facing)
                    if way.y > 0 { close = min(close, person.spot.point.distance(to: robot.spot.point)) }
                }
            }
        }
        #expect(close > 0.35)
    }

    @Test func aStepIsQuickEnoughForSixtyFrames() {
        let start = office()
        var crowd = start.crowd; var day = start.day; let staff = start.staff
        crowd.direct(day.update(OfficeScene(), staff, evening: true, now: now).doing)
        let clock = ContinuousClock(), took = clock.measure { for _ in 0..<600 { crowd.step(1 / 60) } }
        #expect(took / 600 < .milliseconds(12))  // in a debug build; a release build takes a small part of it
    }
}

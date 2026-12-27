import Foundation
import Testing

@testable import HQBuilding

/// Breaks are real (owner change 15): they follow from what someone has done, and never happen while work waits.
@Suite struct BreakTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let staff = Building.opening().workers.values.sorted { $0.id < $1.id }
    private let perks = Set(Perk.allCases)

    private func rest(_ doing: Doing?) -> FloorPlan.Rest? {
        guard case .rest(let number) = doing?.place, FloorPlan.rests.indices.contains(number) else { return nil }
        return FloorPlan.rests[number]
    }
    private func finish(_ minutesAgo: Double, hours: Double) -> OfficeScene.Finish {
        .init(worker: "tech_lead", date: now.addingTimeInterval(-60 * minutesAgo), seconds: hours * 3600)
    }

    @Test(arguments: [[], Set(Perk.allCases)]) func everyoneIdleHasAPlaceOfTheirOwn(perks: Set<Perk>) {
        var day = OfficeDay()
        let doing = day.update(OfficeScene(), staff, evening: false, now: now, perks: perks).doing
        let people = staff.filter { $0.look == .human }.compactMap { rest(doing[$0.id]) }
        #expect(people.count == staff.filter { $0.look == .human }.count && Set(people).count == people.count)
        #expect(people.allSatisfy { $0.perk.map(perks.contains) ?? true } && !people.contains { $0.kind == .nap })
        #expect(people.contains { $0.spot.point.x > Wing.west })
        #expect(people.contains { $0.spot.point.x < Wing.west })
        for robot in staff where robot.look == .toolbot {
            guard case .charging = doing[robot.id]?.place else { Issue.record("\(robot.id)"); continue }
        }
    }

    @Test func aLongTaskIsFollowedByALongerBreak() {
        var scene = OfficeScene(), day = OfficeDay()
        func place(_ finish: OfficeScene.Finish, perks: Set<Perk>) -> FloorPlan.Rest? {
            scene.finishes = [finish]
            return rest(day.update(scene, staff, evening: false, now: now, perks: perks).doing["tech_lead"])
        }
        #expect(place(finish(5, hours: 1), perks: perks)?.kind == .active)
        #expect(place(finish(5, hours: 1), perks: [])?.kind == .active)
        #expect(place(finish(5, hours: 3), perks: perks)?.kind == .nap)
        #expect(place(finish(5, hours: 3), perks: [])?.kind == .active)
        // A short task, or one from an hour ago, is no reason to sleep.
        #expect(place(finish(60, hours: 3), perks: perks)?.kind != .nap)
        #expect(place(finish(5, hours: 0.2), perks: perks)?.kind != .nap)
    }

    @Test func nobodyPlaysWhileWorkWaitsForThem() {
        for state in OfficeScene.Job.State.allCases where state != .paused {
            var scene = OfficeScene(), day = OfficeDay()
            scene.finishes = [finish(1, hours: 3)]
            scene.jobs = [.init(goal: "g", task: "t", title: "", worker: "tech_lead", state: state, since: now)]
            let doing = day.update(scene, staff, evening: false, now: now, perks: perks).doing["tech_lead"]
            if state == .planned {
                #expect(rest(doing).map(FloorPlan.breaks.contains) == true, "work is coming: close by, and no games")
            } else {
                #expect(rest(doing) == nil, "\(state)")
            }
        }
    }

    @Test func aPausedPersonNapsAndARobotStays() {
        var scene = OfficeScene(), day = OfficeDay()
        scene.jobs = ["tech_lead", "qa_engineer"].map {
            .init(goal: "g", task: $0, title: "", worker: $0, state: .paused, since: now)
        }
        let doing = day.update(scene, staff, evening: false, now: now, perks: perks).doing
        #expect(rest(doing["tech_lead"])?.kind == .nap)
        #expect(doing["qa_engineer"]?.place == .desk)
        // Without pods they sit back at the desk, as before; and a break that is switched off ends.
        #expect(day.update(scene, staff, evening: false, now: now).doing["tech_lead"]?.place == .desk)
    }

    @Test func aPlaceIsKeptAsLongAsTheBreakLasts() {
        var day = OfficeDay()
        let first = day.update(OfficeScene(), staff, evening: false, now: now, perks: perks).doing
        var scene = OfficeScene()
        scene.parcels = [.init(id: "p", kind: .question, goal: "g", worker: "tech_lead", title: "")]
        let next = day.update(scene, staff, evening: false, now: now, perks: perks).doing
        for (id, doing) in next where id != "tech_lead" { #expect(doing == first[id]) }
    }
}

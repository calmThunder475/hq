import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQCompany

@Suite("Hiring by workload")
struct HiringTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let role = "backend-developer"

    func person(_ id: String, permanent: Bool = true) -> EmployeeRecord {
        EmployeeRecord(id: id, role: role, name: id, permanent: permanent, hiredAt: start)
    }

    func waiting(_ count: Int, slot: Bool = false, minutes: Double = 11) -> [WorkQueue.Waiting] {
        (0..<count).map {
            .init(
                goal: "g", task: "t\($0)", role: role, project: "default",
                since: start.addingTimeInterval(-minutes * 60), onlyForSlot: slot)
        }
    }

    func seat(_ id: Int, employee: String? = nil) -> Seat {
        Seat(id: id, goal: "g", task: "s\(id)", role: role, project: "default", employee: employee, since: start)
    }

    func decide(_ queue: WorkQueue, _ staff: [EmployeeRecord], after minutes: Double = 0, busy: Set<String> = [])
        -> [Hiring.Decision]
    {
        Hiring.decide(queue, staff: staff, unfinished: busy, opened: start, now: start.addingTimeInterval(minutes * 60))
    }

    @Test func twoTasksOverTenMinutesAndAFreeSlotHireOne() {
        let staff = [person(role)]
        #expect(decide(WorkQueue(waiting: waiting(2)), staff) == [.hire(role: role, waiting: 2)])
        #expect(decide(WorkQueue(waiting: waiting(1)), staff).isEmpty, "one task waits its turn")
        #expect(decide(WorkQueue(waiting: waiting(2, minutes: 9)), staff).isEmpty)
        let full = WorkQueue(waiting: waiting(2), seated: (1...3).map { seat($0) })
        #expect(decide(full, staff).isEmpty, "no free slot: hiring never raises the cap")
        let three = [person(role), person("b2", permanent: false), person("b3", permanent: false)]
        #expect(decide(WorkQueue(waiting: waiting(4)), three).isEmpty, "at most 3 of one role")
    }

    @Test func aCopyLeavesAfterThirtyQuietMinutes() {
        let staff = [person(role), person("b2", permanent: false)]
        let quiet = WorkQueue(lastWaited: [role: start.addingTimeInterval(60)])
        #expect(decide(quiet, staff, after: 30).isEmpty)
        #expect(decide(quiet, staff, after: 31) == [.release(id: "b2")])
        #expect(decide(quiet, staff, after: 31, busy: ["b2"]).isEmpty, "its task waits for the owner")
        var working = quiet
        working.seated = [seat(1, employee: "b2")]
        #expect(decide(working, staff, after: 60).isEmpty)
        #expect(decide(WorkQueue(waiting: waiting(1)), staff, after: 60).isEmpty, "its role has work")
    }

    @Test func theCapCardSaysWhatItCostsAndSaves() throws {
        var queue = WorkQueue(waiting: waiting(6, slot: true), seated: (1...3).map { seat($0) })
        let history = CapAdvice.History(seconds: [role: 9000], tokens: [role: 200_000])
        let advice = try #require(CapAdvice.advise(queue, history: history, now: start))
        #expect(
            advice.text.hasPrefix(
                "6 tasks waiting. Raising the cap from 3 to 5 would finish about 2 hours sooner but uses your plan's "
                    + "usage faster. By earlier tasks, these need about 1.2M tokens either way."))
        #expect(advice.keep == "Keep 3")
        let blank = try #require(CapAdvice.advise(queue, history: .init(), now: start))
        #expect(blank.text.contains("would finish sooner but"), "no made-up number without earlier tasks")
        queue.waiting = waiting(6, slot: false)
        #expect(CapAdvice.advise(queue, history: history, now: start) == nil, "they wait for people, not the cap")
    }

    @Test func theCardComesOnceAndNotAgainForTwoHours() throws {
        let clock = TestClock(start: start)
        let store = try HQStore.open(paths: try HQPaths.temporary(label: "hq-cap"), clock: clock)
        let company = Company(store: store)
        let queue = WorkQueue(waiting: waiting(3, slot: true), seated: (1...3).map { seat($0) })
        func cards() throws -> [QuestionRecord] {
            try store.read { try QuestionRecord.order(Column("rowid")).fetchAll($0) }
        }
        func answer(_ text: String) throws {
            var card = try #require(try cards().last)
            (card.state, card.answer, card.answeredAt) = ("answered", text, clock.now())
            let answered = card
            try store.write { try answered.update($0) }
        }
        for _ in 0..<3 { try company.tellAboutCap(queue) }
        #expect(try cards().count == 1)
        try answer(CapAdvice.later)
        clock.advance(by: .seconds(119 * 60))
        try company.tellAboutCap(queue)
        #expect(try cards().count == 1)
        clock.advance(by: .seconds(60))
        try company.tellAboutCap(queue)
        #expect(try cards().count == 2)
        try answer("Keep 3")
        clock.advance(by: .seconds(3 * 3600))
        try company.tellAboutCap(queue)
        #expect(try cards().count == 2, "kept: not again today")
        clock.advance(by: .seconds(22 * 3600))
        try company.tellAboutCap(queue)
        #expect(try cards().map(\.state) == ["answered", "answered", "pending"])
        try company.tellAboutCap(WorkQueue())
        #expect(try cards().last?.state == "closed", "nothing waits any more")
    }

    @Test func projectsKeepTheirPriority() throws {
        let store = try HQStore.open(paths: try HQPaths.temporary(label: "hq-projects"), clock: TestClock())
        let projects = Projects(store: store)
        #expect(try projects.all() == [Project(name: Project.general)])
        try projects.set(" Coffee shop ", priority: .high)
        try projects.set("General", priority: .low)
        #expect(try projects.all().map(\.title) == ["General", "Coffee shop"])
        #expect(try projects.priorities() == ["default": .low, "Coffee shop": .high])
    }
}

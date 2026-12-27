import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQCompany

@Suite("Training: the rota, the budget and the report")
struct TrainingTests {
    let clock = TestClock()
    let store: HQStore
    let company: Company
    let book: TrainingBook
    static let calendar = NightCalendar.utc

    init() throws {
        store = try HQStore.open(paths: try HQPaths.temporary(label: "hq-training"), clock: clock)
        company = Company(store: store)
        book = TrainingBook(store: store)
    }

    enum NightCalendar {
        static let utc: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            return calendar
        }()
    }

    func seed(_ count: Int = 32) throws {
        try company.seed((0..<count).map { (role: String(format: "role-%02d", $0), name: "Role \($0)") })
    }

    func use(_ tokens: Int, goal: String = "g") throws {
        let now = store.now()
        try store.write { db in
            var row = UsageRecord(
                timestamp: now, goalId: goal, sessionId: nil, inputTokens: tokens, outputTokens: 0,
                cacheWriteTokens: 0, cacheReadTokens: 0, toolCalls: 0)
            try row.insert(db)
        }
    }

    func train(_ person: EmployeeRecord, _ night: Night, _ entry: TrainingBook.Entry = .init()) throws {
        try book.finish(try book.begin(person, night: night), entry)
    }

    @Test(arguments: [(15, 3), (5, 7)])
    func everyoneTrainsOnceInTheDaysTheOwnerSet(days: Int, most: Int) throws {
        try seed()
        try company.hire("role-03", why: "")
        try book.setDays(days)
        var times: [String: Int] = [:]
        for day in 0..<days {
            let group = try book.waiting(on: Night(day: day))
            #expect(group.count <= most)
            for person in group {
                times[person.id, default: 0] += 1
                try train(person, Night(day: day))
            }
            #expect(try book.waiting(on: Night(day: day)).isEmpty, "the night's group is done")
        }
        #expect(times.count == 32 && times.values.allSatisfy { $0 == 1 }, "each once, and never a temporary copy")
        #expect(try book.waiting(on: Night(day: days)).first?.role == "role-00", "then from the start again")
    }

    @Test func aLostNightMovesTheRotaAndAFailedGoKeepsItsPlace() throws {
        try seed(4)
        try book.setDays(2)
        let first = try book.waiting(on: Night(day: 0))
        #expect(first.map(\.id) == ["role-00", "role-01"])
        try train(first[0], Night(day: 0))
        try book.fail(try book.begin(first[1], night: Night(day: 0)))
        #expect(try book.waiting(on: Night(day: 0)).isEmpty, "one go a night")
        // The Mac slept for two nights.
        #expect(try book.waiting(on: Night(day: 3)).map(\.id) == ["role-01", "role-02"])
        #expect(try book.overdue(on: Night(day: 3)) == 1)
    }

    @Test func aToolUpdateMovesItsPeopleToTheFront() throws {
        try seed(6)
        try book.setDays(6)
        let users = ["swift": Set(["role-05"]), "node": ["role-04"]]
        #expect(try book.see(["swift": "6.1", "node": "24"], users: users).isEmpty, "the first look only remembers")
        #expect(try book.waiting(on: Night(day: 0)).map(\.id) == ["role-00"])
        #expect(try book.see(["swift": "6.2", "node": "24"], users: users) == ["role-05"])
        let next = try book.waiting(on: Night(day: 1))
        #expect(next.map(\.id) == ["role-05"])
        try train(next[0], Night(day: 1))
        #expect(try book.waiting(on: Night(day: 2)).map(\.id) == ["role-00"])
    }

    @Test func trainingStaysWithinATenthOfTheWeek() throws {
        try seed(1)
        #expect(try !book.canAffordSession(), "no usage, no budget")
        try use(500_000)
        #expect(try book.canAffordSession())
        try use(30_000, goal: TrainingBook.goal)
        #expect(try !book.canAffordSession(), "30,000 and a guess of 40,000 are more than 53,000")
        try train(try #require(try company.staff().first), Night(day: 0))
        #expect(try book.usage().session == 30_000, "from now on, what sessions really take")
        #expect(try !book.canAffordSession())
        clock.advance(by: .seconds(8 * 24 * 3600))
        try use(400_000)
        #expect(try book.canAffordSession(), "the window rolls")
    }

    @Test func levelsComeFromTheLastFiveScores() {
        #expect(Level([9, 9]) == .new)
        #expect(Level([5, 6, 6]) == .junior)
        #expect(Level([6, 6, 6]) == .mid)
        #expect(Level([1, 1, 8, 8, 8, 8, 8]) == .senior)
    }

    @Test func aChangeAppliesOnlyWhereItsWordsAreOnce() {
        func change(_ before: String, _ after: String) -> CardProposal {
            CardProposal(
                sessionId: 1, role: "r", target: .card, before: before, after: after, why: "", createdAt: .distantPast)
        }
        #expect(change("two", "2").applied(to: "one two") == "one 2")
        #expect(change("o", "0").applied(to: "one two") == nil)
        #expect(change("x", "y").applied(to: "one two") == nil)
        #expect(change("", "- New rule").applied(to: "one\n") == "one\n\n- New rule\n")
    }

    @Test func drillsRotateAndNewOnesComeFirst() throws {
        try seed(1)
        let person = try #require(try company.staff().first)
        func drill(_ id: String) -> Drill { Drill(id: id, title: id, task: "t", fixture: "f", rubric: "r") }
        let first = try book.pick(from: ["a", "b", "c", "d"].map(drill), for: person.id)
        #expect(first.map(\.id) == ["a", "b", "c"])
        var entry = TrainingBook.Entry()
        entry.scores = first.map {
            DrillScore(
                sessionId: 0, employeeId: person.id, drill: $0.id, title: $0.title, score: 7, why: "",
                createdAt: .distantPast)
        }
        try train(person, Night(day: 0), entry)
        #expect(
            try book.pick(from: ["a", "b", "c", "d", "e"].map(drill), for: person.id).map(\.id) == ["d", "e", "a"])
    }

    /// The clock starts on a Friday; Mondays come at 07:00.
    @Test func mondaysReportHoldsTheWeekAndComesOnceHoweverLate() throws {
        try seed(2)
        let staff = try company.staff()
        var entry = TrainingBook.Entry()
        entry.learned = ["Measure first"]
        entry.proposals = [
            CardProposal(
                sessionId: 0, role: "role-00", target: .card, before: "a", after: "b", why: "w",
                createdAt: .distantPast)
        ]
        try train(staff[0], Night(store.now(), Self.calendar), entry)
        try book.note(Night(store.now(), Self.calendar), short: .budget)
        try book.openReportIfDue(minutes: 420, Self.calendar)
        #expect(try book.report(Self.calendar) == nil, "not before Monday")
        clock.advance(by: .seconds(5 * 24 * 3600))
        try train(staff[1], Night(store.now(), Self.calendar))
        try book.openReportIfDue(minutes: 420, Self.calendar)
        let report = try #require(try book.report(Self.calendar))
        #expect(Self.calendar.component(.weekday, from: report.until) == 2)
        #expect(report.lines.map(\.name) == ["Role 0"] && report.lines[0].session.learned == ["Measure first"])
        #expect(
            report.behind == "Nobody is behind: 1 night reached training's tenth of the week's usage. "
                + "Nobody is skipped; they train on the next nights.")
        try book.closeReport()
        try book.openReportIfDue(minutes: 420, Self.calendar)
        #expect(try book.report(Self.calendar) == nil, "once a week")
        clock.advance(by: .seconds(7 * 24 * 3600))
        try book.openReportIfDue(minutes: 420, Self.calendar)
        let next = try #require(try book.report(Self.calendar))
        #expect(next.lines.map(\.name) == ["Role 1"])
        #expect(next.proposals.count == 1, "a change without an answer comes back")
        #expect(next.nights.isEmpty)
    }
}

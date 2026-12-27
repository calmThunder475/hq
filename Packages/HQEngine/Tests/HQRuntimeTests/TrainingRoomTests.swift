import Foundation
import GRDB
import HQCompany
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters
@testable import HQOrchestrator
@testable import HQRuntime

/// Whole nights on a clock that moves by hand, with the real cards and drills and a trainee who answers at once.
@Suite("Training nights")
struct TrainingRoomTests {
    let clock = TestClock()
    let store: HQStore
    let company: Company
    let book: TrainingBook
    let staff: StaffLibrary
    let slots: WorkSlots
    static let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    init() throws {
        let paths = try HQPaths.temporary(label: "hq-nights")
        store = try HQStore.open(paths: paths, clock: clock)
        company = Company(store: store)
        book = TrainingBook(store: store)
        staff = try Office.installStaff(from: Self.repo, paths: paths)
        try company.seed(staff.cards.values.map { (role: $0.role, name: $0.name) })
        slots = WorkSlots(cap: 3, clock: clock, staff: try company.byRole())
        // To the next night, 02:00.
        let hour = Self.calendar.nextDate(
            after: clock.now(), matching: DateComponents(hour: 2), matchingPolicy: .nextTime)
        clock.advance(by: .seconds(try #require(hour).timeIntervalSince(clock.now())))
        try use(10_000_000, goal: "g")
    }

    func use(_ tokens: Int, goal: String = TrainingBook.goal) throws {
        let now = store.now()
        try store.write { db in
            var row = UsageRecord(
                timestamp: now, goalId: goal, sessionId: nil, inputTokens: tokens, outputTokens: 0,
                cacheWriteTokens: 0, cacheReadTokens: 0, toolCalls: 0)
            try row.insert(db)
        }
    }

    func room(
        near: Bool = false, versions: [String: String] = [:],
        train: @escaping @Sendable (TrainingBrief) async throws -> TrainingEnd
    ) -> TrainingRoom {
        TrainingRoom(
            book: book, company: company, paths: store.paths, staff: staff, shift: NightShift(isOn: true),
            calendar: Self.calendar, slots: slots, redactor: store.redactor, versions: { versions },
            nearLimit: { near }, train: train,
            draft: { _, _, _ in HQDrill(title: "New", task: "t", fixture: "f", rubric: "- 10: r") })
    }

    static func good(_ brief: TrainingBrief, _ json: String = "{}") throws -> TrainingEnd {
        .done(
            try JSONDecoder().decode(HQTraining.self, from: Data(json.utf8)),
            HQScores(scores: brief.drills.map { .init(drill: $0.id, score: 8, why: "Good") }))
    }

    func night(_ room: TrainingRoom) async throws -> TrainingRoom.Step {
        var step = try await room.step()
        while step.goesOn { step = try await room.step() }
        return step
    }

    @Test func fifteenNightsTrainEveryoneOnceWithinTheBudget() async throws {
        let seen = Mutex<[String: Int]>([:])
        let room = room { brief in
            seen.withLock { $0[brief.role, default: 0] += 1 }
            try self.use(20_000)
            return try Self.good(brief)
        }
        for _ in 0..<15 {
            #expect(try await night(room) == .finished)
            clock.advance(by: .seconds(24 * 3600))
            try use(1_500_000, goal: "g")
        }
        let times = seen.withLock { $0 }
        #expect(times.count == 32 && times.values.allSatisfy { $0 == 1 })
        #expect(try book.scores().values.allSatisfy { $0.count == 3 })
    }

    @Test func nightsStayShortForWorkForTheLimitAndForTheBudget() async throws {
        let calls = Mutex(0)
        let busy = room { brief in
            calls.withLock { $0 += 1 }
            return try Self.good(brief)
        }
        await slots.ask([.init(goal: "g", task: "t", role: "intern", project: "p", order: 0)])
        #expect(try await busy.step() == .short(.work))
        await slots.withdraw()
        for seat in await slots.queue().seated { await slots.give(back: seat) }
        #expect(try await room(near: true) { _ in .notNow }.step() == .short(.limit))
        try use(1_100_000)
        #expect(try await busy.step() == .short(.budget))
        #expect(calls.withLock { $0 } == 0)
        clock.advance(by: .seconds(12 * 3600))
        #expect(try await busy.step() == .outside, "daytime")
        var off = busy
        off = TrainingRoom(
            book: book, company: company, paths: store.paths, staff: staff, shift: NightShift(),
            calendar: Self.calendar, slots: slots, redactor: store.redactor, train: off.train)
        clock.advance(by: .seconds(12 * 3600))
        #expect(try await off.step() == .outside, "the night shift is off until the owner turns it on")
    }

    @Test func aNewSwiftBringsTheMobileDeveloperToTheNextNight() async throws {
        let order = Mutex<[String]>([])
        let train: @Sendable (TrainingBrief) async throws -> TrainingEnd = { brief in
            order.withLock { $0.append(brief.role) }
            return try Self.good(brief)
        }
        #expect(try await night(room(versions: ["swift": "6.3"], train: train)) == .finished)
        #expect(!order.withLock { $0.contains("mobile-developer") })
        clock.advance(by: .seconds(24 * 3600))
        #expect(try await night(room(versions: ["swift": "6.4"], train: train)) == .finished)
        #expect(order.withLock { $0[3] } == "mobile-developer")
    }

    @Test func hqWritesTheNotesAndKeepsOnlyChangesThatFit() async throws {
        let notes = MemoryNotes(dataRoot: store.paths.dataRoot)
        let file = notes.role("backend-developer")
        try notes.append(["a", "a again"], to: file, title: "Notes", redactor: store.redactor)
        let reply = """
            {"notes": ["a, once"], "learned": ["Node 26 is out"], "proposals": [
              {"target": "card", "before": "permissions: [W, T]", "after": "permissions: [W, T, Web]", "why": "x"},
              {"target": "card", "before": "not there", "after": "y", "why": "x"},
              {"target": "handbook", "before": "", "after": "- Say thanks.", "why": "kind"}]}
            """
        let room = room { brief in
            #expect(brief.role != "backend-developer" || brief.notes == ["a", "a again"])
            return try Self.good(brief, reply)
        }
        #expect(try await night(room) == .finished)
        #expect(notes.entries(file) == ["a, once"])
        let proposals = try book.proposals(.pending)
        #expect(!proposals.isEmpty && proposals.allSatisfy { $0.target == .handbook }, "front matter is the owner's")
        try book.answer(try #require(proposals.first?.id), .approved)
        clock.advance(by: .seconds(24 * 3600))
        #expect(try await room.step() == .drafted(1))
        let role = try #require(proposals.first?.role)
        #expect(Drill.all(in: room.drills.appending(path: role)).map(\.id).contains("change-1"))
    }

    @Test func everyRoleHasDrillsThatAddUpToTen() throws {
        for role in staff.cards.keys {
            let drills = Drill.all(in: Self.repo.appending(path: "Staff/drills/\(role)"))
            #expect(drills.count >= 3, "\(role)")
            for drill in drills {
                let points = drill.rubric.split(separator: "\n").compactMap { line in
                    line.split(separator: ":").first.flatMap { Int($0.dropFirst(2)) }
                }
                #expect(points.reduce(0, +) == 10, "\(role)/\(drill.id)")
            }
        }
        let text = try String(contentsOf: Self.repo.appending(path: "Staff/drills/sources.yml"), encoding: .utf8)
        let sources = TrainingSources(text)
        #expect(sources.roles.values.allSatisfy { $0.isSubset(of: staff.cards.keys) })
        #expect(sources.domains(for: "mobile-developer") == ["developer.apple.com", "swift.org"])
    }

    @Test func theOwnerDecidesOnEachChangeAndCanPutNotesBack() async throws {
        let rig = try OfficeRig(staff: Self.repo)
        let office = rig.office
        let intern = try #require(try office.company.staff().first { $0.role == "intern" })
        let card = try #require(office.staff.cards["intern"])
        let line = try #require(card.body.split(separator: "\n").first { $0.hasPrefix("- ") }).description
        func change(_ target: CardProposal.Target, _ before: String, _ after: String) -> CardProposal {
            CardProposal(
                sessionId: 0, role: "intern", target: target, before: before, after: after, why: "",
                createdAt: .distantPast)
        }
        var entry = TrainingBook.Entry()
        entry.proposals = [
            change(.card, line, "- New rule."), change(.handbook, "", "- Say thanks."), change(.card, line, "x"),
        ]
        entry.notes = (["old"], ["tidy"])
        let notes = MemoryNotes(dataRoot: office.setup.paths.dataRoot)
        let file = notes.role("intern")
        try notes.append(["tidy", "newer"], to: file, title: "Notes", redactor: office.store.redactor)
        try office.book.finish(try office.book.begin(intern, night: Night(day: 1)), entry)

        try await office.answer(proposal: 1, approve: true)
        #expect(office.staff.cards["intern"]?.body.contains("- New rule.") == true)
        #expect(office.staff.cards["intern"]?.permissions == card.permissions)
        try await office.answer(proposal: 2, approve: false)
        #expect(!office.handbookText.contains("Say thanks"))
        await #expect(throws: CardProblem.self) { try await office.answer(proposal: 3, approve: true) }
        #expect(try office.book.proposals(.pending).map(\.id) == [3], "it stays until the owner says no")
        try await office.revertNotes(session: 1)
        try await office.revertNotes(session: 1)
        #expect(notes.entries(file) == ["old", "newer"])
        #expect(try await office.staffPage().groups.flatMap(\.people).allSatisfy { $0.level == .new })
        await rig.tearDown()
    }
}

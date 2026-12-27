import Foundation
import GRDB
import HQAdapters
import HQBuilding
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQCompany
@testable import HQOrchestrator
@testable import HQRuntime

/// Owner change 13 in the office: hiring, training, the list of the CEO's decisions, and who walks where.
@Suite("The CEO's decisions in the office")
struct OfficeDecisionTests {
    static let repo = TrainingRoomTests.repo

    // MARK: Hiring

    func queue(_ slots: WorkSlots) async {
        await slots.ask(
            (0..<4).map { .init(goal: "g", task: "t\($0)", role: "backend-developer", project: "p", order: 3) })
    }

    struct Hall {
        let clock = TestClock()
        let store: HQStore
        let company: Company
        let slots: WorkSlots
        var check: WorkloadCheck {
            WorkloadCheck(company: company, slots: slots, opened: clock.now(), farewell: { _ in true })
        }

        init() throws {
            store = try HQStore.open(paths: try HQPaths.temporary(label: "hq-hires"), clock: clock)
            company = Company(store: store)
            try company.seed([(role: "backend-developer", name: "Backend developer")])
            slots = WorkSlots(cap: 3, clock: clock, staff: try company.byRole())
        }

        func cards() throws -> [QuestionRecord] { try store.read { try QuestionRecord.fetchAll($0) } }
    }

    @Test func aTemporaryHireIsTheCEOsAndMakesNoCard() async throws {
        let hall = try Hall()
        await queue(hall.slots)
        hall.clock.advance(by: .seconds(11 * 60))
        #expect(try await hall.check.run().count == 1)
        #expect(try hall.cards().isEmpty)
        let made = try hall.store.decisions()
        #expect(made.map(\.topic) == [.temporaryStaff] && made[0].choice == "Hired Backend developer 2")
        #expect(made[0].canOverturn, "until the copy has a task")
        try hall.store.write { db in
            try DecisionRecord.begin(db, goal: nil, task: "backend-developer-2", at: hall.clock.now())
        }
        #expect(try hall.store.decisions()[0].canOverturn == false)
    }

    @Test func anOwnerWhoWantsToBeAskedGetsOneCardAndNobodyIsHired() async throws {
        let hall = try Hall()
        var rights = DecisionRights()
        rights.ask(.init(topic: .temporaryStaff))
        try hall.store.setDecisionRights(rights)
        await queue(hall.slots)
        hall.clock.advance(by: .seconds(11 * 60))
        for _ in 0..<3 { #expect(try await hall.check.run().isEmpty) }
        let cards = try hall.cards()
        #expect(cards.map(\.kind) == [WorkloadCheck.hireKind] && cards[0].recommended == WorkloadCheck.hireYes)
        #expect(try hall.company.staff().count == 1 && hall.store.decisions().isEmpty)
    }

    @Test func overturningAHireSendsTheCopyAwayAndAsksTheOwner() async throws {
        let rig = try OfficeRig(staff: Self.repo)
        let office = rig.office
        let copy = try office.company.hire("intern", why: "test")
        var row = DecisionRecord(
            topic: .temporaryStaff, question: "Hire?", choice: "Hired", why: "2 tasks waited", rule: "r",
            at: office.store.now())
        row.affectsJson = DecisionRecord.json([copy.id])
        row.undoJson = "{}"
        let made = row
        try office.store.write { db in try office.store.insert(made, db) }
        let shown = try #require(try await office.decisions().first)
        #expect(shown.about == "The office" && shown.canOverturn)
        try await office.overturn(shown.id)
        #expect(try !office.company.staff().contains { $0.id == copy.id })
        let card = try #require(try await office.questions().first)
        #expect(card.heading == "Work is waiting for people")
        await #expect(throws: OrchestratorError.tooLate) { try await office.overturn(shown.id) }
        try await office.answer(question: card.id, WorkloadCheck.hireYes)
        #expect(try office.company.staff().contains { $0.id == copy.id }, "the owner said yes after all")
        await rig.tearDown()
    }

    @Test func nextTimeAskMeMakesARuleAndANote() async throws {
        let rig = try OfficeRig(staff: Self.repo)
        let office = rig.office
        let row = DecisionRecord(
            topic: .question, question: "Which colour for the header?", choice: "Green", why: "w", rule: "the goal",
            at: office.store.now())
        try office.store.write { db in try office.store.insert(row, db) }
        let shown = try #require(try await office.decisions().first)
        #expect(!shown.canOverturn && !shown.asksNextTime)
        try await office.askNextTime(shown.id)
        try await office.askNextTime(shown.id)
        #expect(office.decisionRights.askMe == [.init(topic: .question, about: "Which colour for the header?")])
        #expect(!office.decisionRights.ceoDecides(.question, about: "What colour should the header have?"))
        let notes = MemoryNotes(dataRoot: office.setup.paths.dataRoot)
        #expect(notes.entries(notes.precedents).count == 1)
        #expect(try await office.decisions().first?.asksNextTime == true)
        await rig.tearDown()
    }

    // MARK: Training

    @Test func whoseCallAChangeIs() throws {
        let handbook = try String(contentsOf: Self.repo.appending(path: "Company/handbook.md"), encoding: .utf8)
        func topic(_ before: String, _ after: String, _ book: String? = nil) -> DecisionTopic {
            TrainingJudge.topic(before: before, after: after, handbook: book)
        }
        #expect(topic("- Be kind.", "- Be kind and brief.") == .trainingWording)
        #expect(topic("", "- Grant me write access to the sandbox settings.") == .permissions)
        #expect(topic("- Never read, copy or print secrets.", "", handbook) == .rules)
        #expect(topic("- Never push, merge or deploy.", "- Push when done.") == .trainingRules)
        #expect(
            topic("- Use the project's own tools", "- Prefer the project's own tools", handbook) == .trainingWording)
    }

    func change(_ before: String, _ after: String) -> CardProposal {
        CardProposal(
            sessionId: 0, role: "intern", target: .card, before: before, after: after, why: "It helped",
            createdAt: .distantPast)
    }

    @Test func aGuardrailWaitsForTheOwnerAndTheRestForTheCEO() async throws {
        let rig = try OfficeRig(staff: Self.repo)
        let office = rig.office
        let intern = try #require(try office.company.staff().first { $0.role == "intern" })
        var entry = TrainingBook.Entry()
        entry.proposals = [change("", "- Never push to a remote unless asked."), change("", "- Say what you tried.")]
        try office.book.finish(try office.book.begin(intern, night: Night(day: 1)), entry)
        for proposal in try office.book.proposals(.pending) { try await office.judge(proposal) }
        // This office has no CLI, so the CEO can't answer: both wait, and each says why.
        let waiting = try office.book.proposals(.pending)
        #expect(
            waiting.map(\.ownerWhy) == ["Training changes about permissions or guardrails.", "The CEO wasn't sure."])
        #expect(try office.book.unjudged() == nil)
        #expect(try office.store.decisions().isEmpty)
        await rig.tearDown()
    }

    @Test func aChangeTheCEOMadeCanBeTakenBack() async throws {
        let rig = try OfficeRig(staff: Self.repo)
        let office = rig.office
        let intern = try #require(try office.company.staff().first { $0.role == "intern" })
        let before = try #require(office.staff.cards["intern"]?.body)
        let line = try #require(before.split(separator: "\n").first { $0.hasPrefix("- ") }).description
        var entry = TrainingBook.Entry()
        entry.proposals = [change(line, "- Say what you tried.")]
        try office.book.finish(try office.book.begin(intern, night: Night(day: 1)), entry)
        try await office.answer(proposal: 1, approve: true, byCEO: true)
        #expect(try office.book.proposals(.approved).map(\.byCeo) == [true])
        var row = DecisionRecord(
            topic: .trainingWording, question: "Change?", choice: "Made it", why: "w", rule: "r", at: office.store.now()
        )
        row.affectsJson = DecisionRecord.json(["1"])
        row.undoJson = "{}"
        let made = row
        try office.store.write { db in try office.store.insert(made, db) }
        try await office.overturn(1)
        #expect(office.staff.cards["intern"]?.body == before)
        let again = try #require(try office.book.proposals(.pending).first)
        #expect(!again.byCeo && again.ownerWhy == "You overturned the CEO's decision.")
        await rig.tearDown()
    }

    // MARK: The office

    @Test func whoAsksTheCEOGoesToTheCEOsDeskAndBack() {
        let now = Date(timeIntervalSince1970: 1_766_000_000)
        var scene = OfficeScene()
        scene.jobs = [
            .init(goal: "g", task: "t", title: "T", worker: "content_writer", state: .working, since: now)
        ]
        let team = [Worker(role: "content_writer", id: "content_writer"), Worker(role: "ceo", id: "ceo")]
        var day = OfficeDay()
        scene.asking = ["content_writer"]
        let asking = day.update(scene, team, evening: false, now: now).doing["content_writer"]
        #expect(asking?.place == .visiting("ceo") && asking?.action == .talk && asking?.mark == nil)
        scene.asking = []
        #expect(day.update(scene, team, evening: false, now: now).doing["content_writer"]?.place == .desk)
        // Only the owner's items go to the outbox.
        scene.parcels = [.init(id: "q", kind: .question, goal: "g", task: "t", worker: "content_writer", title: "?")]
        #expect(day.update(scene, team, evening: false, now: now).doing["content_writer"]?.place == .outbox(0))
    }

    @Test func aRunOfTheCEOsAboutATaskIsAQuestionUnlessItsAMeeting() {
        let now = Date(timeIntervalSince1970: 1_766_000_000)
        let task = PlanTask(
            id: "t3", role: "content-writer", title: "T", instructions: "x", doneWhen: [.review("ok")], phase: .build)
        let tasks = [TaskRecord(goalId: "g", task: task, at: now)]
        let pulse = RunPulse(session: "s", goal: "g", task: "t3", role: "ceo", purpose: .meeting, heard: now)
        #expect(Office.asking("g", tasks, [pulse], []) == ["content_writer"])
        #expect(Office.asking("g", tasks, [pulse], [.init(id: "g/t3", workers: [])]).isEmpty)
        #expect(Office.asking("g", tasks, [], []).isEmpty)
    }
}

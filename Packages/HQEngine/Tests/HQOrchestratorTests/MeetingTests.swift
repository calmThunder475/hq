import Foundation
import GRDB
import HQAdapters
import HQApprovals
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQOrchestrator

/// Calls `onStart` with each request before the fake runs it, so a test can act "during" a meeting.
final class HookedAdapter: AgentAdapter {
    let inner: RecordingAdapter
    let onStart = Mutex<(@Sendable (RunRequest) -> Void)?>(nil)

    init(_ inner: RecordingAdapter) { self.inner = inner }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        onStart.withLock { $0 }?(request)
        return inner.start(request, gate: gate)
    }
}

/// Decision meetings (owner changes b, part 8) on the fake adapter.
@Suite("Decision meetings")
struct MeetingTests {
    static let brief = """
        Brief.

        ```hq-brief
        {"question": "Which storage should the greeting use?", "constraints": "No new dependencies.", \
        "facts": "The app already uses SQLite.", "options": [{"label": "A", "detail": "SQLite"}, \
        {"label": "B", "detail": "A JSON file"}], "attendees": ["tech-lead", "product-manager", "nobody", "ceo"]}
        ```
        """
    static let card = """
        ```hq-decision
        {"summary": "Store greetings in SQLite or a JSON file?", "options": [{"label": "A", "detail": "SQLite: \
        tech-lead, backend-developer"}, {"label": "B", "detail": "JSON: product-manager"}], \
        "disagreements": "Whether SQLite is overkill.", "recommended": "A"}
        ```
        """

    static func says(_ role: String, changed: Bool) -> Scenario.Script {
        CEOTests.meeting(
            role, "Position of \(role): A.\n\n```hq-round\n{\"option\": \"A\", \"changed\": \(changed)}\n```")
    }

    struct Rig {
        let world: World
        let adapter: HookedAdapter
        let orchestrator: Orchestrator

        var requests: [RunRequest] { adapter.inner.requests.withLock { $0 } }
        func meetings(_ role: String) -> [RunRequest] {
            requests.filter { $0.purpose == .meeting && $0.role == role }
        }
    }

    func rig(changed: Bool = false, budget: Int = 150_000) throws -> Rig {
        let world = try World()
        let ship = Scenario.Script(
            match: .init(purpose: .work, role: "ceo"),
            steps: Shapes.opening(OrchestratorConfig.readTools) + [Shapes.result("Shipped.")])
        let runs = [
            CEOTests.question("decision"), CEOTests.meeting("ceo", Self.brief, occurrence: 1),
            CEOTests.meeting("ceo", Self.card, occurrence: 2), Self.says("backend-developer", changed: changed),
            Self.says("tech-lead", changed: changed), Self.says("product-manager", changed: changed), ship,
        ]
        let adapter = HookedAdapter(RecordingAdapter(world.fake(try Shapes.scenario(runs))))
        var config = OrchestratorConfig()
        config.staff = CEOTests.ceoOnly
        config.meetingTokenBudget = budget
        return Rig(world: world, adapter: adapter, orchestrator: world.orchestrator(adapter, config: config))
    }

    func start(_ rig: Rig) async throws -> GoalProgress {
        try await rig.orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        return try await rig.orchestrator.advance("g1")
    }

    func card(_ rig: Rig) throws -> QuestionRecord {
        try #require(try rig.world.store.read { try QuestionRecord.fetchOne($0) })
    }

    @Test func aRealChoiceBecomesAMeetingAndADecisionCardOnlyTheOwnerResolves() async throws {
        let rig = try rig()
        let progress = try await start(rig)
        guard case .waiting = progress else {
            Issue.record("expected waiting, got \(progress)")
            return
        }
        // The asker, then the CEO's choices that are hired and not the CEO.
        let attended = Set(rig.requests.filter { $0.purpose == .meeting && $0.role != "ceo" }.map(\.role))
        #expect(attended == ["backend-developer", "tech-lead", "product-manager"])
        // Positions come from the brief alone: no position prompt holds another attendee's words.
        for role in attended {
            let position = try #require(rig.meetings(role).first)
            #expect(!position.prompt.contains("Position of"), "\(role)'s position saw someone else's")
            #expect(position.prompt.contains("Which storage should the greeting use?"))
        }
        // Round 1 sees the positions; nobody changed their mind, so the meeting ends after it.
        #expect(rig.meetings("tech-lead").count == 2)
        #expect(rig.meetings("tech-lead")[1].prompt.contains("Position of product-manager"))
        let decision = try card(rig)
        #expect(decision.kind == "decision")
        #expect(decision.recommended == "A")
        #expect(decision.question.hasPrefix("Store greetings in SQLite or a JSON file?"))
        #expect(decision.question.contains("Still disputed: Whether SQLite is overkill."))
        #expect(try rig.world.task("g1", "t2").taskState == .blocked(.decision))
        let held = try #require(try rig.world.store.events(goal: "g1").first { $0.kind == "meeting.held" })
        let path = try #require(
            (try JSONDecoder().decode([String: JSONValue].self, from: Data(held.payload.utf8)))["transcript"]?
                .stringValue)
        #expect(try String(contentsOf: URL(filePath: path), encoding: .utf8).contains("Position of tech-lead"))

        // No timeout resolves it: 30 simulated days later the card still waits for the owner.
        try await rig.world.clock.sleep(until: rig.world.clock.now().addingTimeInterval(30 * 86_400))
        let later = try await rig.orchestrator.advance("g1")
        guard case .waiting = later else {
            Issue.record("expected waiting, got \(later)")
            return
        }
        #expect(try card(rig).state == "pending")

        // The owner's call resumes the asker, becomes a precedent, and the Report links the meeting.
        try await rig.orchestrator.answerQuestion(decision.id, answer: "A, SQLite")
        let done = try await rig.orchestrator.advance("g1")
        guard case .readyToMerge(let report) = done else {
            Issue.record("expected a Report, got \(done)")
            return
        }
        #expect(report.meetings == [path])
        #expect(ReportRenderer.markdown(report).contains("## Decision meetings"))
        let notes = MemoryNotes(dataRoot: rig.world.paths.dataRoot)
        #expect(notes.entries(notes.precedents).first?.hasSuffix("→ A, SQLite") == true)
        let resumed = rig.requests.first { $0.task == "t2" && $0.resume != nil }
        #expect(resumed?.resume?.note.contains("The owner answered: A, SQLite") == true)
        let after = rig.requests.first { $0.task == "t3" }
        #expect(after?.limits?.systemPrompt?.contains("→ A, SQLite") == true, "later runs see the precedent")
    }

    @Test func aMeetingHasAtMostThreeRounds() async throws {
        let rig = try rig(changed: true)
        _ = try await start(rig)
        #expect(rig.meetings("tech-lead").count == 4, "a position and three rounds")
        let held = try #require(try rig.world.store.events(goal: "g1").first { $0.kind == "meeting.held" })
        #expect(held.payload.contains("\"rounds\":3"))
    }

    @Test func theOwnersMidMeetingNoteIsAnsweredInTheNextRound() async throws {
        let rig = try rig()
        let orchestrator = rig.orchestrator
        let file = rig.world.paths.dataRoot.appending(path: "meetings/g1-t2-1.md"), live = Mutex("")
        rig.adapter.onStart.withLock {
            $0 = { request in
                if request.purpose == .meeting, request.role == "product-manager" {
                    live.withLock { if $0.isEmpty { $0 = (try? String(contentsOf: file, encoding: .utf8)) ?? "" } }
                    try? orchestrator.addMeetingNote(goal: "g1", task: "t2", text: "What about cost?")
                }
            }
        }
        _ = try await start(rig)
        let positions = rig.requests.filter { $0.purpose == .meeting && $0.prompt.contains("Write your own position") }
        #expect(positions.allSatisfy { !$0.prompt.contains("What about cost?") })
        let round = try #require(rig.meetings("tech-lead").dropFirst().first)
        #expect(round.prompt.contains("### The owner adds\nWhat about cost?"))
        // The notes can be read while the meeting goes on: the first position is there before the last one starts.
        let early = live.withLock { $0 }
        #expect(early.contains("Position of backend-developer") && !early.contains("Position of product-manager"))
    }

    @Test func theOwnerCanSendTheCardBackForAnotherRound() async throws {
        let rig = try rig()
        _ = try await start(rig)
        let first = try card(rig)
        try await rig.orchestrator.answerQuestion(first.id, answer: Orchestrator.anotherRound("And offline?"))
        let progress = try await rig.orchestrator.advance("g1")
        guard case .waiting = progress else { return #expect(Bool(false), "\(progress)") }
        // One round more, from what was said before, and then a new card that only the owner answers.
        let lead = rig.meetings("tech-lead")
        #expect(lead.count == 3)
        let prompt = try #require(lead.last?.prompt)
        #expect(prompt.contains("discussion round 2") && prompt.contains("### The owner adds\nAnd offline?"))
        #expect(prompt.contains("Position of product-manager"))
        let cards = try rig.world.store.read {
            try QuestionRecord.order(Column("created_at"), Column("rowid")).fetchAll($0)
        }
        #expect(cards.map(\.state) == ["answered", "pending"] && cards.map(\.kind) == ["decision", "decision"])
        let notes = MemoryNotes(dataRoot: rig.world.paths.dataRoot)
        #expect(notes.entries(notes.precedents).isEmpty, "a question isn't a decision")

        try await rig.orchestrator.answerQuestion(try #require(cards.last).id, answer: "A, SQLite")
        guard case .readyToMerge(let report) = try await rig.orchestrator.advance("g1") else {
            return #expect(Bool(false), "expected a Report")
        }
        #expect(report.meetings.count == 1)
        let text = try String(contentsOfFile: report.meetings[0], encoding: .utf8)
        #expect(text.contains("## Round 1") && text.contains("## Round 2") && text.hasPrefix("# Decision meeting: "))
    }

    @Test func runningOutOfBudgetSendsWhatWasSaidSoFar() async throws {
        let rig = try rig(budget: 40)
        _ = try await start(rig)
        let decision = try card(rig)
        #expect(decision.question.contains("ran out of its usage budget"))
        #expect(decision.recommended == nil)
        #expect(rig.meetings("ceo").count == 1, "no decision-card run past the budget")
        #expect(try rig.world.task("g1", "t2").taskState == .blocked(.decision))
    }

    @Test func meetingSessionsCantWriteFiles() throws {
        let world = try World()
        var config = OrchestratorConfig()
        config.staff = RoleCardRunTests.staff
        let executor = RunExecutor(
            store: world.store, adapter: world.fake(try Scenario.bundled("happy")),
            gate: OwnerGate(store: world.store, redactor: Redactor()), config: config,
            budget: BudgetMeter(), live: LiveRuns())
        for role in ["backend-developer", "frontend-developer", "tech-lead", "market-researcher", "ceo"] {
            let request = RunRequest(
                goal: "g1", task: "t1", role: role, purpose: .meeting, prompt: "x",
                workingDirectory: world.paths.worktrees.appending(path: "g1/t1"))
            let (_, scope) = try executor.prepare(request)
            #expect(scope.tools.isDisjoint(with: ["Edit", "Write", "Bash", "Skill"]), "\(role): \(scope.tools)")
            let write = DecisionEngine.evaluate(
                ToolCall(session: "s", tool: "Write", input: ["file_path": "a.txt", "content": "x"]), scope: scope,
                state: GateState(handshake: true), grants: [])
            #expect(write == .deny(.notOnRoleList("Write"), rule: "tool:not-on-role-list"))
        }
    }
}

import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQOrchestrator

/// The M4 trial re-run's findings 14 to 17: goals that stopped with nothing in the Inbox, and Discard.
@Suite("Goals that stopped are rescued")
struct GoalRescueTests {
    /// Answers the CEO's planning runs from a list; anything else plays the happy scenario.
    final class Planner: AgentAdapter {
        let world: World
        let replies: Mutex<[String]>
        let prompts = Mutex<[String]>([])

        init(_ world: World, _ replies: [String]) {
            self.world = world
            self.replies = Mutex(replies)
        }

        func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
            var runs: [Scenario.Script] = []
            if request.purpose == .plan {
                prompts.withLock { $0.append(request.prompt) }
                runs = [Shapes.planRun(replies.withLock { $0.isEmpty ? "" : $0.removeFirst() })]
            }
            let scenario = try! Shapes.scenario(runs)
            return world.fake(scenario).start(request, gate: gate)
        }
    }

    /// A run that says nothing until it is stopped, as a hung CLI would.
    final class Hung: AgentAdapter {
        func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
            let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
            return AgentRun(sessionID: "s", events: events) {
                continuation.yield(.exited(status: 143))
                continuation.finish()
            }
        }
    }

    func create(_ orchestrator: Orchestrator) async throws {
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
    }

    func questions(_ world: World) throws -> [QuestionRecord] {
        try world.store.read { try QuestionRecord.order(Column("rowid")).fetchAll($0) }
    }

    /// Finding 15's cause: the brief left out phases the checker insists on.
    @Test func theCEOsBriefNamesEveryPhaseAMediumPlanNeeds() {
        let brief = Prompts.ceoPlan(goal: "x", title: "x", reask: nil, roles: ["ceo"], staff: StaffLibrary())
        let phases = PlanValidator.requiredPhases(.medium, ui: false).map(\.rawValue)
        #expect(phases == ["think", "plan", "build", "review", "test", "ship", "reflect"])
        #expect(brief.contains("in each of these phases: \(phases.joined(separator: ", "))"))
    }

    /// Finding 15's other half: a good plan was thrown away because a second opinion on it failed.
    @Test func aGoodPlanIsKeptWhenPlanningItAgainFails() async throws {
        let world = try World()
        let good = Shapes.mediumPlan(builds: 1)
        var bad = good
        bad.tasks.removeAll { $0.phase == .ship || $0.phase == .reflect }
        let badText = try Shapes.planText(bad)
        let planner = Planner(world, [badText, try Shapes.planText(good), badText])
        var config = OrchestratorConfig()
        config.router = ModelRouter(store: world.store)
        let orchestrator = world.orchestrator(planner, config: config)
        try await create(orchestrator)
        let goal = try #require(try world.store.goal("g1"))
        #expect(try await orchestrator.plan(goal) == nil)
        #expect(try world.store.goal("g1")?.state == .running)
        #expect(try world.store.tasks(goal: "g1").count == good.tasks.count)
        #expect(planner.prompts.withLock { $0.count } == 3)
        #expect(try world.store.events(goal: "g1").contains { $0.kind == "router.kept_plan" })
    }

    @Test func aPlanThatDoesNotWorkOutIsACardAndTheOwnersNoteReachesTheCEO() async throws {
        let world = try World()
        let planner = Planner(
            world,
            ["I can't plan that.", "Still no.", try Shapes.planText(Shapes.mediumPlan(builds: 1))])
        let orchestrator = world.orchestrator(planner)
        try await create(orchestrator)
        guard case .problem = try await orchestrator.advance("g1") else { Issue.record("no problem"); return }
        let card = try #require(try questions(world).first)
        #expect(card.kind == Card.planKind && card.state == "pending")
        #expect(card.question.contains("I can't plan that."))
        // A relaunch moves the goal again: it stays on its card and spends nothing.
        guard case .problem = try await orchestrator.advance("g1") else { Issue.record("no problem"); return }
        #expect(planner.prompts.withLock { $0.count } == 1)

        try await orchestrator.answerQuestion(card.id, answer: "Try again: The CEO plans it once more")
        _ = try await orchestrator.advance("g1")
        #expect(planner.prompts.withLock { $0.last }?.contains("The owner says") == false)
        let second = try #require(try questions(world).last)
        try await orchestrator.answerQuestion(second.id, answer: "Only compare prices.")
        _ = try await orchestrator.advance("g1")
        #expect(planner.prompts.withLock { $0.last }?.contains("Only compare prices.") == true)
        #expect(try world.store.goal("g1")?.planJson != nil)
    }

    @Test(.timeLimit(.minutes(1))) func aSilentPlanningRunIsStoppedAndBecomesACard() async throws {
        let world = try World()
        var config = OrchestratorConfig()
        config.timeouts.planSilence = .milliseconds(150)
        let orchestrator = world.orchestrator(Hung(), config: config)
        try await create(orchestrator)
        guard case .problem(let problem) = try await orchestrator.advance("g1") else {
            Issue.record("no problem")
            return
        }
        #expect(problem.title.contains("went silent"))
        #expect(try questions(world).map(\.state) == ["pending"])
        #expect(try world.store.read { try SessionRecord.fetchOne($0) }?.state != "running")
    }

    /// Finding 16, t4: the owner answered while the held run was still ending, and the answer was overwritten.
    @Test func anAnswerGivenWhileTheHeldRunIsEndingIsNotLost() async throws {
        let world = try World()
        let adapter = EarlyAnswer(world.fake(try Scenario.bundled("needs-approval")))
        let orchestrator = world.orchestrator(adapter)
        adapter.answer = { id in try? await orchestrator.answerApproval(id, allow: true) }
        adapter.store = world.store
        try await create(orchestrator)
        guard case .readyToMerge = try await orchestrator.advance("g1") else {
            Issue.record(
                "\(try world.store.tasks(goal: "g1").map { "\($0.id) \($0.state) \($0.blockedReason ?? "")" })")
            return
        }
        #expect(adapter.answered.withLock { $0 } == 1)
    }

    /// Finding 16 as the coffee-shop goal stood: t4's answer was lost and t5's decision was never filed.
    @Test func recoveryPassesOnALostAnswerAndFilesAMissingCard() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Shapes.scenario([])))
        let now = world.clock.now()
        @Sendable func task(_ id: String) -> TaskRecord {
            let plan = PlanTask(
                id: id, role: "backend-developer", title: id, instructions: "x", dependsOn: [],
                doneWhen: [.review("ok")], size: .small, phase: .build, skill: nil, touches: [])
            var record = TaskRecord(goalId: "g1", task: plan, at: now)
            record.sessionId = "cli-\(id)"
            return record
        }
        try await create(orchestrator)
        try await orchestrator.setGoal("g1") { $0.state = .running }
        try world.store.write { db in
            var lost = task("t4")
            lost.resumePurpose = "work"
            lost.set(.blocked(.approval), at: now)
            try lost.insert(db)
            var approval = ApprovalRecord(
                id: "a1", sessionId: "cli-t4", goalId: "g1", taskId: "t4", tool: "Bash", summary: "ls", inputHash: "h",
                rule: nil, createdAt: now)
            approval.state = .allowed
            try approval.insert(db)
            var unasked = task("t5")
            unasked.detail = "The CEO asks: how do you want to unblock it?"
            unasked.set(.blocked(.decision), at: now)
            try unasked.insert(db)
        }
        #expect(try await orchestrator.recover().resuming == ["g1/t4"])
        let lost = try world.task("g1", "t4")
        #expect(lost.taskState == .working && lost.resumeNote?.contains("The owner allowed `ls` once") == true)
        let card = try #require(try questions(world).first)
        #expect(card.taskId == "t5" && card.question.contains("how do you want to unblock it?"))
        #expect(try await orchestrator.recover().resuming == ["g1/t4"], "a second launch files no second card")
        #expect(try questions(world).count == 1)

        try await orchestrator.answerQuestion(card.id, answer: "The files are there now.")
        let task = try world.task("g1", "t5")
        #expect(task.taskState == .working && task.sessionId == nil, "not the reviewer's session")
        #expect(task.notes?.hasPrefix("The owner answered: The files are there now.") == true)
    }

    /// Finding 17: a goal can be discarded while its CEO run is live, and mid-way with an open card.
    @Test(.timeLimit(.minutes(1))) func discardStopsAPlanningGoal() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(Hung())
        try await create(orchestrator)
        let moving = Task { try await orchestrator.advance("g1") }
        while try world.store.read({ try SessionRecord.fetchCount($0) }) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        try await orchestrator.discard(goal: "g1")
        #expect(try await moving.value == .failed([]))
        #expect(try world.store.goal("g1")?.state == .discarded)
        #expect(try questions(world).isEmpty)
    }

    @Test func discardClosesTheCardsAndMovesWorktreesToTheTrash() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("needs-approval")))
        try await create(orchestrator)
        guard case .waiting = try await orchestrator.advance("g1") else { Issue.record("not waiting"); return }
        let worktrees = world.paths.worktrees.appending(path: "g1").path
        #expect(FileManager.default.fileExists(atPath: worktrees))
        try await orchestrator.discard(goal: "g1")
        #expect(!FileManager.default.fileExists(atPath: worktrees))
        let trash = world.paths.dataRoot.deletingLastPathComponent().appending(path: "Trash").path
        #expect(try !FileManager.default.contentsOfDirectory(atPath: trash).isEmpty)
        #expect(FileManager.default.fileExists(atPath: world.paths.history.appending(path: "g1.bundle").path))
        let open = try world.store.read { try ApprovalRecord.filter(Column("state") == "pending").fetchCount($0) }
        #expect(open == 0)
        #expect(try await orchestrator.advance("g1") == .failed([]))
        await #expect(throws: OrchestratorError.self) { try await orchestrator.discard(goal: "g1") }
    }
}

/// Answers a held call after HQ has filed it but before the run that asked has ended.
final class EarlyAnswer: AgentAdapter, @unchecked Sendable {
    let inner: any AgentAdapter
    var store: HQStore?
    var answer: (@Sendable (String) async -> Void)?
    let answered = Mutex(0)

    init(_ inner: any AgentAdapter) { self.inner = inner }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        let run = inner.start(request, gate: gate)
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        Task {
            for await event in run.events {
                if case .exited = event, let store = self.store,
                    let id = try? store.read({ db in
                        try ApprovalRecord.filter(Column("state") == "pending").fetchOne(db)?.id
                    })
                {
                    self.answered.withLock { $0 += 1 }
                    await self.answer?(id)
                }
                continuation.yield(event)
            }
            continuation.finish()
        }
        return AgentRun(sessionID: run.sessionID, events: events) { run.stop() }
    }
}

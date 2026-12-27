import Foundation
import HQApprovals
import HQModel
import HQStore
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// The owner's budget for one goal (gate 1, Q9).
@Suite("Goal budget", .timeLimit(.minutes(2)))
struct BudgetTests {
    /// The happy goal, with what two messages of each work run used; the first is told twice, as the CLI does.
    static func scenario() throws -> Scenario {
        var scenario = try Scenario.bundled("happy")
        func usage(_ atMs: Int, _ id: String) -> Scenario.Step {
            Shapes.step(
                atMs,
                [
                    "type": "assistant", "session_id": "x",
                    "message": ["id": .string(id), "content": [], "usage": ["cache_read_input_tokens": 10_000]],
                ])
        }
        let index = try #require(scenario.runs.firstIndex { $0.match.purpose == .work })
        for step in [usage(560, "m1"), usage(570, "m1"), usage(900, "m2")] {
            let place = scenario.runs[index].steps.firstIndex { $0.atMs > step.atMs } ?? 0
            scenario.runs[index].steps.insert(step, at: place)
        }
        return scenario
    }

    func start(_ world: World, _ budget: GoalBudget) async throws -> (Orchestrator, GoalProgress) {
        let orchestrator = world.orchestrator(world.fake(try Self.scenario()))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none, budget: budget)
        return (orchestrator, try await orchestrator.advance("g1"))
    }

    func isReady(_ progress: GoalProgress) -> Bool { if case .readyToMerge = progress { true } else { false } }

    @Test func tokensStopARunMidWayAndTheOwnersRaiseGoesOn() async throws {
        let world = try World()
        // The plan uses 14,600; the first work run passes the limit with its second message.
        let (orchestrator, progress) = try await start(world, GoalBudget(tokens: 30_000))
        #expect(progress == .budgetPaused)
        #expect(try world.task("g1", "t1").taskState == .blocked(.budget))
        #expect(try world.store.use(goal: "g1").tokens == 34_600, "a stopped run's tokens are kept")

        // Not enough: it stays where it is.
        try await orchestrator.setBudget("g1", GoalBudget(tokens: 34_000))
        #expect(try await orchestrator.advance("g1") == .budgetPaused)
        try await orchestrator.setBudget("g1", GoalBudget(tokens: 5_000_000))
        let task = try world.task("g1", "t1")
        #expect(task.taskState == .working)
        #expect(task.resumeNote == "The owner raised this goal's budget to 5,000,000 tokens. Continue.")
        #expect(isReady(try await orchestrator.advance("g1")))
    }

    @Test func stopKeepsTheWorkAndStartsNothing() async throws {
        let world = try World()
        let (orchestrator, _) = try await start(world, GoalBudget(toolCalls: 3))
        let worktrees = try world.store.tasks(goal: "g1").compactMap(\.worktree)
        try await orchestrator.stopGoal("g1")
        #expect(try world.store.goal("g1")?.state == .failed)
        #expect(!worktrees.isEmpty && worktrees.allSatisfy { FileManager.default.fileExists(atPath: $0) })
        let sessions = try world.store.usageTotals(goal: "g1")
        #expect(try await orchestrator.advance("g1") == .failed([]))
        #expect(try world.store.usageTotals(goal: "g1") == sessions)
    }

    @Test func aGoalWhoseLastRunPassesTheLimitIsStillDone() async throws {
        let free = try World()
        _ = try await start(free, GoalBudget())
        let total = try free.store.use(goal: "g1").tokens
        let world = try World()
        let (_, progress) = try await start(world, GoalBudget(tokens: total - 1))
        #expect(isReady(progress))
    }

    @Test func theGateDeniesOnceTheBudgetIsUsedUp() async throws {
        let world = try World()
        let gate = OwnerGate(store: world.store, redactor: world.store.redactor)
        gate.register(
            RunScope(
                goal: "g1", task: "t1", employee: "backend-developer", tools: OrchestratorConfig.workTools,
                worktree: world.paths.worktrees.appending(path: "g1/t1"), listenerFolder: world.paths.run))
        await gate.sessionStarted(goal: "g1", task: "t1", sessionID: "s1")
        let meter = BudgetMeter(limit: GoalBudget(toolCalls: 2))
        gate.setMeter(meter, for: "g1")
        let ask = DecisionRequest(
            goal: "g1", task: "t1", sessionID: "s1", tool: "Bash", input: ["command": "git status"])
        // Only the run's own stream counts: asking or claiming an event never does.
        for _ in 0..<5 { #expect(await gate.decide(ask) == .allow) }
        meter.spend(toolCalls: 3)
        guard case .deny(let reason) = await gate.decide(ask) else { return #expect(Bool(false), "over budget") }
        #expect(reason.contains("Goal budget reached. End your turn"))
        meter.set(GoalBudget(toolCalls: 10))
        #expect(await gate.decide(ask) == .allow)
    }

    /// On a recorded run, the messages' own counts match the total it reports, but for what it wrote.
    @Test func aRecordedRunIsCountedMessageByMessage() throws {
        let file = RunObserverTests.fixtures.appending(path: "run1-sandbox/stream.jsonl")
        let parser = StreamParser(redactor: Redactor())
        let events = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            .flatMap { parser.parse(line: String($0)) }
        var observer = RunObserver(check: HandshakeVerifier(expectedTools: []).start(), budget: BudgetMeter())
        observer.handshakeDone = true
        for event in events { _ = observer.observe(event) }
        let total = try #require(observer.result).usage
        #expect(observer.heard.cacheRead == total.cacheRead && observer.heard.cacheWrite == total.cacheWrite)
        #expect(observer.heard.input == total.input && observer.heard.output <= total.output)
        for case .usage(let id, let usage) in events {
            let line = try #require(AgentEvent.usage(message: id, usage).streamJSON()).encodedString
            #expect(parser.parse(line: line) == [.usage(message: id, usage)], "a replay counts the same")
        }
    }

    @Test func limitsAndWords() {
        let budget = GoalBudget(toolCalls: 100, tokens: 0)
        #expect(budget == GoalBudget(toolCalls: 100) && budget.isSet && !GoalBudget().isSet)
        #expect(!budget.isExceeded(by: GoalUse(toolCalls: 100, tokens: 9_999_999)))
        #expect(budget.isExceeded(by: GoalUse(toolCalls: 101)))
        #expect(budget.raised(past: GoalUse(toolCalls: 250)) == GoalBudget(toolCalls: 400))
        #expect(GoalUse(toolCalls: 7, tokens: 5).line(of: budget) == "7 of 100 tool calls")
    }
}

import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

@Suite("Goal replay (CEO E1)")
struct ReplayTests {
    /// Runs a scenario to its end, answering like an owner would: Allow, the recommended answer.
    func runAsOwner(_ world: World, _ scenario: Scenario, goal: String = "g1") async throws -> GoalProgress {
        let orchestrator = world.orchestrator(world.fake(scenario))
        var progress: GoalProgress
        if goal == DemoGoal.id {
            progress = try await orchestrator.startDemo()
        } else {
            try await orchestrator.createGoal(
                id: goal, title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
            progress = try await orchestrator.advance(goal)
        }
        for _ in 0..<6 {
            guard case .waiting = progress else { break }
            let (approvals, questions) = try world.store.read { db in
                (
                    try ApprovalRecord.filter(Column("state") == "pending").fetchAll(db),
                    try QuestionRecord.filter(Column("state") == "pending").fetchAll(db)
                )
            }
            for approval in approvals { try await orchestrator.answerApproval(approval.id, allow: true) }
            for question in questions { try await orchestrator.answerQuestion(question.id, answer: "A") }
            progress = try await orchestrator.advance(goal)
        }
        return progress
    }

    func roundTrip(_ name: String, goal: String = "g1") async throws {
        let original = try World()
        let first = try await runAsOwner(original, try Scenario.bundled(name), goal: goal)
        let export = try ScenarioExporter(store: original.store).export(goal: goal)
        // Through the file format, as a saved export would go.
        let replay = try GoalReplay.decode(try export.encoded())
        #expect(replay == export)

        let again = try World()
        let orchestrator = again.orchestrator(
            DecisionInjector.adapter(for: replay, clock: again.clock, git: again.git.git))
        let last = try await DecisionInjector.replay(replay, on: orchestrator)
        #expect(last?.label == first.label, "\(name): \(String(describing: last)) vs \(first)")
        let states = try ScenarioExporter.taskStates(goal: goal, store: again.store)
        #expect(states == replay.taskStates, "\(name)")
        #expect(!replay.taskStates.isEmpty)
    }

    @Test(arguments: ["happy", "qa-fail-then-pass", "needs-approval", "question", "rate-limit", "crash"])
    func exportThenReplayGivesTheSameStatesPerTask(_ name: String) async throws {
        try await roundTrip(name)
    }

    @Test func theDemoGoalRoundTrips() async throws {
        try await roundTrip("demo", goal: DemoGoal.id)
    }

    @Test func theExportCarriesTheOwnerDecisionsAtTheirPoints() async throws {
        let world = try World()
        _ = try await runAsOwner(world, try Scenario.bundled("needs-approval"))
        let export = try ScenarioExporter(store: world.store).export(goal: "g1")
        #expect(
            export.ownerDecisions == [
                OwnerDecision(seq: 1, action: .answerApproval, id: "a-g1-t2-1", task: "t2", allow: true)
            ])
        #expect(export.advances == 2)
        #expect(export.taskStates["t2"]?.contains("blocked(approval)") == true)
        let resumed = export.adapterEvents.runs.filter { $0.match.task == "t2" && $0.match.resume == true }
        #expect(resumed.count == 1)
        #expect(resumed.first?.steps.contains { $0.decide?.tool == "Bash" } == true)
        for run in export.adapterEvents.runs {
            #expect(zip(run.steps, run.steps.dropFirst()).allSatisfy { $0.atMs <= $1.atMs }, "times never go back")
        }
        if let dump = ProcessInfo.processInfo.environment["HQ_DUMP_EXPORT"] {
            try export.encoded().write(to: URL(filePath: dump))
        }
    }

    @Test func anExportHasNoKeysNoHomeFolderAndNoWorktreePaths() async throws {
        let world = try World()
        let key = "sk-ant-api03-" + String(repeating: "Q", count: 40)
        var scenario = try Scenario.bundled("happy")
        let leak = "Used \(key) from \(FileManager.default.homeDirectoryForCurrentUser.path)/.config/secret."
        scenario.runs.insert(
            Scenario.Script(
                match: .init(purpose: .work, task: "t1"),
                steps: Shapes.opening(OrchestratorConfig.workTools) + [
                    Scenario.Step(atMs: 300, event: Shapes.text(leak)), Shapes.result("Done. \(key)"),
                ]),
            at: 0)
        _ = try await runAsOwner(world, scenario)
        let text =
            String(
                bytes: try ScenarioExporter(store: world.store).export(goal: "g1").encoded(), encoding: .utf8) ?? ""
        #expect(!text.isEmpty)
        #expect(!text.contains(key))
        #expect(!text.contains(FileManager.default.homeDirectoryForCurrentUser.path))
        #expect(!text.contains(world.paths.workRoot.path))
        #expect(!text.contains("/worktrees/"))
        #expect(text.contains("[redacted]"))
        #expect(text.contains("{{cwd}}"))
    }

    @Test func theStreamGoesToPrivateSessionLogsNotTheDatabase() async throws {
        let world = try World()
        _ = try await runAsOwner(world, try Scenario.bundled("needs-approval"))
        let (kinds, sessions) = try world.store.read { db in
            (
                Set(try String.fetchAll(db, sql: "SELECT DISTINCT kind FROM events")),
                try SessionRecord.fetchAll(db)
            )
        }
        #expect(!kinds.contains(RunExecutor.agentEventKind))
        #expect(!kinds.contains(OwnerGate.askedKind))
        #expect(kinds.isSuperset(of: ["run.started", "run.ended", "task.state", "goal.advanced", "owner.decision"]))
        #expect(!sessions.isEmpty)
        for session in sessions {
            let path = try #require(session.logPath)
            #expect(path.hasPrefix(world.paths.logs.path))
            let mode = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
            #expect(mode == 0o600, "\(path)")
            #expect(try !SessionLog.read(URL(filePath: path)).isEmpty)
        }
        let held = try #require(sessions.first { $0.taskId == "t2" && !$0.resumed })
        let lines = try SessionLog.read(URL(filePath: try #require(held.logPath)))
        #expect(lines.contains { $0.kind == OwnerGate.askedKind && $0.payload.contains("npm install -g") })
    }

    @Test func mapKeepsTheEventTypeTaskToolAndSummary() throws {
        let event = AgentEvent.toolStart(id: "toolu_1", name: "Bash", summary: "swift test")
        let record = EventRecord(
            timestamp: Date(), kind: RunExecutor.agentEventKind,
            payload: String(bytes: try JSONEncoder().encode(event), encoding: .utf8) ?? "", goalId: "g1", taskId: "t2")
        let steps = ScenarioExporter.map(record)
        #expect(steps.count == 1)
        let parsed = steps.first?.event?.objectValue.map { StreamParser(redactor: Redactor()).parse($0) }
        #expect(parsed == [event])
        let unknown = EventRecord(timestamp: Date(), kind: RunExecutor.agentEventKind, payload: "{not json")
        #expect(
            ScenarioExporter.map(unknown).first?.event?.objectValue.map { StreamParser(redactor: Redactor()).parse($0) }
                == [.unknown("?")])
        #expect(ScenarioExporter.map(EventRecord(timestamp: Date(), kind: "task.state", payload: "{}")).isEmpty)
    }
}

@Suite("Release isolation")
struct ReleaseIsolationTests {
    static let repoRoot = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Each package target's dependencies, read from Package.swift.
    static func packageGraph() throws -> [String: [String]] {
        let text = try String(contentsOf: repoRoot.appending(path: "Packages/HQEngine/Package.swift"), encoding: .utf8)
        let target = try Regex(
            #"\.(?:target|executableTarget|testTarget)\(\s*name:\s*"([^"]+)"(?:,\s*dependencies:\s*\[([^\]]*)\])?"#)
        let quoted = try Regex(#""([^"]+)""#)
        var graph: [String: [String]] = [:]
        for match in text.matches(of: target) {
            guard let name = match.output[1].substring.map(String.init) else { continue }
            let list = match.output[2].substring.map(String.init) ?? ""
            graph[name] = list.matches(of: quoted).compactMap { $0.output[1].substring.map(String.init) }
        }
        return graph
    }

    /// The HQEngine products the app target links, read from project.yml.
    static func appProducts() throws -> [String] {
        let yaml = try String(contentsOf: repoRoot.appending(path: "project.yml"), encoding: .utf8)
        guard let start = yaml.range(of: "\n  HQ:\n"), let end = yaml.range(of: "\n  hq-hook:\n") else { return [] }
        let block = yaml[start.upperBound..<end.lowerBound]
        return block.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("product: ") ? String(trimmed.dropFirst("product: ".count)) : nil
        }
    }

    @Test func theAppNeverLinksTheTestSupportModule() throws {
        let graph = try Self.packageGraph()
        #expect(graph["HQTestSupport"]?.contains("HQOrchestrator") == true, "the graph was read")
        let products = try Self.appProducts()
        #expect(!products.isEmpty, "project.yml's app target was found")
        var reachable: Set<String> = []
        var queue = products
        while let next = queue.popLast() {
            guard reachable.insert(next).inserted else { continue }
            queue += graph[next] ?? []
        }
        #expect(!reachable.contains("HQTestSupport"), "the HQ app reaches \(reachable.sorted())")
        #expect(!reachable.contains("hq-engine-testhost"))
        for target in graph.keys where !target.hasSuffix("Tests") && target != "hq-engine-testhost" {
            #expect(
                graph[target]?.contains("HQTestSupport") != true, "\(target) is shipped code and links HQTestSupport")
        }
    }
}

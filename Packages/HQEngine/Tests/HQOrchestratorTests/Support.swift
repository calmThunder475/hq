import Foundation
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Temporary roots, a store and git on virtual time.
struct World {
    let paths: HQPaths
    let clock: ImmediateClock
    let store: HQStore
    let git: HQGit

    /// `before` may leave an older HQ's data there first.
    init(before: (HQPaths) throws -> Void = { _ in }) throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "hq-orch-\(UUID().uuidString)")
        paths = HQPaths(dataRoot: base.appending(path: "data"), workRoot: base.appending(path: "HQ"))
        try paths.createFolders()
        try before(paths)
        clock = ImmediateClock()
        store = try HQStore.open(paths: paths, clock: clock)
        git = HQGit(paths: paths, redactor: Redactor(), trash: TestTrash(folder: base.appending(path: "Trash")))
    }

    func orchestrator(
        _ adapter: any AgentAdapter, config: OrchestratorConfig = OrchestratorConfig(),
        commands: any CommandRunner = DeferredCommands()
    ) -> Orchestrator {
        Orchestrator(store: store, git: git, adapter: adapter, clock: clock, config: config, commands: commands)
    }

    func fake(_ scenario: Scenario) -> FakeAdapter {
        FakeAdapter(scenario: scenario, clock: clock, redactor: Redactor(), git: git.git)
    }

    func task(_ goal: String, _ id: String) throws -> TaskRecord {
        try #require(try store.tasks(goal: goal).first { $0.id == id })
    }
}

/// Event shapes from the claude 2.1.353 fixtures, for scenarios built in tests.
enum Shapes {
    static func opening(_ tools: Set<String>, mode: String = "dontAsk") -> [Scenario.Step] {
        [
            step(0, ["type": "system", "subtype": "hook_started", "hook_event": "SessionStart", "session_id": "x"]),
            step(
                40,
                [
                    "type": "system", "subtype": "hook_response", "hook_event": "SessionStart",
                    "hook_name": "SessionStart:startup", "exit_code": 0, "outcome": "success", "session_id": "x",
                ]),
            step(
                50,
                [
                    "type": "system", "subtype": "init", "session_id": "x", "cwd": "{{cwd}}",
                    "tools": .array(tools.sorted().map { .string($0) }), "mcp_servers": [],
                    "model": "claude-sonnet-5-5",
                    "permissionMode": .string(mode), "sandbox_enabled": true,
                ]),
        ]
    }

    static func result(_ text: String, at atMs: Int = 400) -> Scenario.Step {
        step(
            atMs,
            [
                "type": "result", "subtype": "success", "is_error": false, "num_turns": 1, "session_id": "x",
                "result": .string(text), "usage": ["input_tokens": 10, "output_tokens": 5],
            ])
    }

    /// An assistant text message.
    static func text(_ text: String) -> JSONValue {
        [
            "type": "assistant", "session_id": "x",
            "message": ["role": "assistant", "content": [["type": "text", "text": .string(text)]]],
        ]
    }

    static func step(_ atMs: Int, _ event: JSONValue) -> Scenario.Step {
        Scenario.Step(atMs: atMs, event: event, decide: nil, write: nil, commit: nil, exit: nil)
    }

    static func write(_ atMs: Int, _ path: String, _ text: String) -> Scenario.Step {
        Scenario.Step(atMs: atMs, event: nil, decide: nil, write: .init(path: path, text: text), commit: nil, exit: nil)
    }

    static func commit(_ atMs: Int, _ message: String) -> Scenario.Step {
        Scenario.Step(atMs: atMs, event: nil, decide: nil, write: nil, commit: message, exit: nil)
    }

    static func planRun(_ text: String, attempt: Int? = nil) -> Scenario.Script {
        Scenario.Script(
            match: .init(purpose: .plan, attempt: attempt),
            steps: opening(OrchestratorConfig.readTools) + [result(text)])
    }

    static func planText(_ plan: Plan) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return "Here's the plan.\n\n```json\n" + (String(bytes: try encoder.encode(plan), encoding: .utf8) ?? "")
            + "\n```"
    }

    /// An M plan with `builds` parallel build tasks, each touching only its own file.
    static func mediumPlan(builds: Int) -> Plan {
        func task(
            _ id: String, _ role: String, _ phase: Phase, _ deps: [String], skill: String? = nil, touches: [String] = []
        )
            -> PlanTask
        {
            PlanTask(
                id: id, role: role, title: "Task \(id)", instructions: "Do \(id).", dependsOn: deps,
                doneWhen: phase == .build ? [.file("work/\(id).txt")] : [.review("done")], size: .small, phase: phase,
                skill: skill, touches: touches)
        }
        let buildIDs = (1...builds).map { "b\($0)" }
        var tasks = [
            task("think", "product-manager", .think, [], skill: "office-hours", touches: ["docs/design.md"]),
            task("plan", "tech-lead", .plan, ["think"], skill: "plan-eng-review", touches: ["docs/plan.md"]),
        ]
        tasks += buildIDs.map { task($0, "backend-developer", .build, ["plan"], touches: ["work/\($0).txt"]) }
        tasks += [
            task("review", "tech-lead", .review, buildIDs, skill: "review"),
            task("test", "qa-engineer", .test, ["review"], skill: "build-check"),
            task("ship", "ceo", .ship, ["test"], skill: "gstack-ship"),
            task("retro", "ceo", .reflect, ["ship"], skill: "retro"),
        ]
        return Plan(size: .medium, ui: false, tasks: tasks)
    }

    /// The happy scenario's runs behind `runs`, so the first matching custom run wins.
    static func scenario(_ runs: [Scenario.Script], base: String = "happy") throws -> Scenario {
        var scenario = try Scenario.bundled(base)
        scenario.runs = runs + scenario.runs
        return scenario
    }
}

/// Counts live runs and holds the first wave of build runs until three are live, so the cap is observable.
final class CountingAdapter: AgentAdapter {
    let inner: any AgentAdapter
    let wave: Int
    struct Counts {
        var live = 0
        var peak = 0
        var arrived = 0
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(Counts())

    init(_ inner: any AgentAdapter, wave: Int) {
        self.inner = inner
        self.wave = wave
    }

    var peak: Int { state.withLock { $0.peak } }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        state.withLock { value in
            value.live += 1
            value.peak = max(value.peak, value.live)
        }
        let run = inner.start(request, gate: gate)
        let holds = request.purpose == .work && request.task.hasPrefix("b")
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        Task {
            if holds { await self.arrive() }
            for await event in run.events {
                if case .exited = event { self.state.withLock { $0.live -= 1 } }
                continuation.yield(event)
            }
            continuation.finish()
        }
        return AgentRun(sessionID: run.sessionID, events: events) { run.stop() }
    }

    func arrive() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let release = state.withLock { value -> [CheckedContinuation<Void, Never>] in
                value.arrived += 1
                if value.arrived < wave {
                    value.waiting.append(continuation)
                    return []
                }
                let all = value.waiting + [continuation]
                value.waiting = []
                return all
            }
            for waiter in release { waiter.resume() }
        }
    }
}

/// Answers every `done_when` command with a fixed status.
struct FixedCommands: CommandRunner {
    let status: Int32
    func run(_ command: String, in directory: URL) async -> (status: Int32, output: String)? {
        (status, "ran \(command)")
    }
}

import Foundation
import HQGit
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQRuntime

/// A goal with two dependent build tasks. The first makes up a code word that appears in no prompt, so the second
/// can only get it from the first's committed file. The live test runs it on the real CLI; `TwoTaskGoalTests` runs
/// it on scripted employees.
enum TwoTaskGoal {
    static let id = "two-tasks"
    static let wordFile = "codeword.txt"
    static let signFile = "sign.txt"

    static var plan: Plan {
        let settled = "The goal is tiny and settled: ask no questions and make no other files."
        return Plan(
            size: .medium, ui: false,
            tasks: [
                PlanTask(
                    id: "think", role: "product-manager", title: "Note the goal",
                    instructions: "Write docs/design.md: two sentences saying what the goal makes. \(settled)",
                    doneWhen: [.file("docs/design.md")], phase: .think, touches: ["docs/design.md"]),
                PlanTask(
                    id: "plan", role: "tech-lead", title: "Note the plan",
                    instructions: "Write docs/plan.md: two sentences, \(wordFile) first, then \(signFile) from it. "
                        + settled,
                    dependsOn: ["think"], doneWhen: [.file("docs/plan.md")], phase: .plan, touches: ["docs/plan.md"]),
                PlanTask(
                    id: "b1", role: "backend-developer", title: "Make up the code word",
                    instructions: "Create \(wordFile) at the top of the worktree: one line holding one made-up word "
                        + "of 8 capital letters A-Z, and nothing else. In your reply, don't say what the word is. "
                        + settled,
                    dependsOn: ["plan"], doneWhen: [.file(wordFile)], phase: .build, touches: [wordFile]),
                PlanTask(
                    id: "b2", role: "frontend-developer", title: "Write the sign",
                    instructions: "Read \(wordFile), which the task before yours made and which is already in your "
                        + "worktree. Create \(signFile) next to it with one line: SIGN: followed by a space and that "
                        + "word. Don't change \(wordFile). \(settled)",
                    dependsOn: ["b1"], doneWhen: [.file(signFile)], phase: .build, touches: [signFile]),
                PlanTask(
                    id: "review", role: "tech-lead", title: "Review the goal",
                    instructions: "Check that \(signFile) repeats the word in \(wordFile). \(settled)",
                    dependsOn: ["b1", "b2"], doneWhen: [.review("both files are there and agree")], phase: .review),
                PlanTask(
                    id: "test", role: "qa-engineer", title: "Test the goal",
                    instructions: "Check that \(wordFile) is one word of 8 capitals and \(signFile) repeats it. "
                        + settled,
                    dependsOn: ["review"], doneWhen: [.review("both files hold what the goal asks")], phase: .test),
                PlanTask(
                    id: "ship", role: "ceo", title: "Ship to the goal branch",
                    instructions: "Say in one sentence that the goal is ready; never push. \(settled)",
                    dependsOn: ["test"], doneWhen: [.review("said")], phase: .ship),
                PlanTask(
                    id: "retro", role: "ceo", title: "Look back",
                    instructions: "Say in one sentence how it went. \(settled)",
                    dependsOn: ["ship"], doneWhen: [.review("said")], phase: .reflect),
            ])
    }

    static func create(in office: Office, budgetToolCalls: Int?) async throws {
        try await office.orchestrator.createGoal(
            id: id, title: "A code word and its sign",
            prompt: "Make \(wordFile) with a made-up word of 8 capital letters, then \(signFile) that repeats it.",
            kind: .none, budget: GoalBudget(toolCalls: budgetToolCalls))
    }

    static func script(_ match: Scenario.Match, write: Scenario.Write? = nil, reply: String) -> Scenario.Script {
        let events: [JSONValue] = [
            ["type": "system", "subtype": "hook_started", "hook_event": "SessionStart", "session_id": "x"],
            [
                "type": "system", "subtype": "hook_response", "hook_event": "SessionStart",
                "hook_name": "SessionStart:startup", "exit_code": 0, "outcome": "success", "session_id": "x",
            ],
            [
                "type": "system", "subtype": "init", "session_id": "x", "cwd": "{{cwd}}",
                "tools": ["Read", "Grep", "Glob"], "mcp_servers": [], "model": "scripted",
                "permissionMode": "dontAsk", "sandbox_enabled": true,
            ],
        ]
        let result: JSONValue = [
            "type": "result", "subtype": "success", "is_error": false, "num_turns": 1, "session_id": "x",
            "result": .string(reply), "usage": ["input_tokens": 0, "output_tokens": 0],
        ]
        var steps = events.enumerated().map { Scenario.Step(atMs: $0.offset * 10, event: $0.element) }
        if let write { steps.append(Scenario.Step(atMs: 100, write: write)) }
        steps.append(Scenario.Step(atMs: 200, event: result))
        return Scenario.Script(match: match, steps: steps)
    }

    static func planScript() throws -> Scenario.Script {
        let json = String(bytes: try JSONEncoder().encode(plan), encoding: .utf8) ?? ""
        return script(.init(purpose: .plan), reply: "Here's the plan.\n\n```json\n\(json)\n```")
    }

    /// Plays `runs`, then the happy scenario's, each reporting the tools its request asked for (the handshake
    /// checks them against the role card).
    static func scripted(
        _ runs: [Scenario.Script], paths: HQPaths, clock: any EngineClock = ImmediateClock()
    ) throws -> @Sendable (RunRequest, any ApprovalGate) -> AgentRun? {
        var scenario = try Scenario.bundled("happy")
        scenario.runs = runs + scenario.runs
        let all = scenario
        let git = HQGit(paths: paths, redactor: Redactor())
        return { request, gate in
            var scenario = all
            let tools = JSONValue.array((request.limits?.tools ?? []).map { .string($0) })
            for run in scenario.runs.indices {
                for step in scenario.runs[run].steps.indices {
                    guard case .object(var event) = scenario.runs[run].steps[step].event, event["tools"] != nil
                    else { continue }
                    event["tools"] = tools
                    scenario.runs[run].steps[step].event = .object(event)
                }
            }
            let fake = FakeAdapter(scenario: scenario, clock: clock, redactor: Redactor(), git: git.git)
            return fake.start(request, gate: gate)
        }
    }

    /// Every task's work, scripted.
    static func workScripts() throws -> [Scenario.Script] {
        let writes = [
            "think": Scenario.Write(path: "docs/design.md", text: "One.\n"),
            "plan": Scenario.Write(path: "docs/plan.md", text: "Two.\n"),
            "b1": Scenario.Write(path: wordFile, text: "QUILTERS\n"),
            "b2": Scenario.Write(path: signFile, text: "SIGN: QUILTERS\n"),
        ]
        return try [planScript()]
            + writes.map { script(.init(purpose: .work, task: $0.key), write: $0.value, reply: "Done.") }
    }

    /// Scripts the CEO's plan and leaves every other run to the CLI.
    static func planOnly(_ paths: HQPaths) throws -> @Sendable (RunRequest, any ApprovalGate) -> AgentRun? {
        let answer = try scripted([planScript()], paths: paths)
        return { request, gate in request.purpose == .plan ? answer(request, gate) : nil }
    }

    /// Both tasks have their own commit by their own author, the second task's branch holds the first's commit and
    /// file, the word got across, and the goal branch has both files.
    static func check(_ office: Office) throws {
        let repo = office.setup.paths.work.appending(path: id)
        func git(_ arguments: String...) throws -> String {
            try office.git.git.run(arguments, in: repo).output.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for (task, author, file) in [
            ("b1", "Backend developer (HQ)", wordFile), ("b2", "Frontend developer (HQ)", signFile),
        ] {
            let commit = try git("log", "-1", "--format=%H", "hq/\(id)/\(task)", "--", file)
            #expect(!commit.isEmpty, "\(task) committed \(file)")
            #expect(try git("show", "-s", "--format=%an", commit) == author)
            #expect(try office.store.events(goal: id).contains { $0.kind == "task.committed" && $0.taskId == task })
        }
        let word = try git("show", "hq/\(id)/b1:\(wordFile)")
        print("two-task goal: the code word is \(word)")
        #expect(word.wholeMatch(of: /[A-Z]{8}/) != nil)
        #expect(try git("show", "hq/\(id)/b2:\(wordFile)") == word, "b2's branch has b1's file")
        #expect(try git("show", "hq/\(id)/b2:\(signFile)") == "SIGN: \(word)", "b2 read b1's word")
        #expect(try git("show", "hq/\(id)/main:\(wordFile)") == word)
        #expect(try git("show", "hq/\(id)/main:\(signFile)") == "SIGN: \(word)")
        #expect(!(try git("ls-tree", "-r", "--name-only", "hq/\(id)/main").contains("profraw")))
    }
}

/// `OfficeSetup.answers`: some runs scripted, the rest left to the CLI.
@Suite("Scripted answers in a real office", .serialized)
struct TwoTaskGoalTests {
    /// The live goal's plan and checks, offline: the plan is valid with every role hired and the checks hold.
    @Test func theTwoTaskGoalPassesItsChecksOnScriptedEmployees() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let runs = try TwoTaskGoal.workScripts()
        let claude = try OfficeRig.standIn(in: bin, version: "2.1.353")
        let rig = try OfficeRig(claude: claude, staff: EvalTests.repo) { try TwoTaskGoal.scripted(runs, paths: $0) }
        try await rig.office.launch()
        try await TwoTaskGoal.create(in: rig.office, budgetToolCalls: nil)
        let progress = await rig.office.kick(TwoTaskGoal.id)
        if case .readyToMerge = progress {
            try TwoTaskGoal.check(rig.office)
        } else {
            let error = await rig.office.lastError[TwoTaskGoal.id] ?? ""
            Issue.record("expected a Report, got \(String(describing: progress)) \(error)")
        }
        await rig.tearDown()
    }

    /// M6: a goal that stood still when the Mac slept goes on when it wakes, though nothing else has changed.
    @Test func aGoalGoesOnWhenTheMacWakes() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let runs = try TwoTaskGoal.workScripts(), claude = try OfficeRig.standIn(in: bin, version: "2.1.353")
        let rig = try OfficeRig(claude: claude, staff: EvalTests.repo) { try TwoTaskGoal.scripted(runs, paths: $0) }
        let office = rig.office
        try await office.launch()
        try await TwoTaskGoal.create(in: office, budgetToolCalls: nil)
        await office.refresh()
        #expect(await office.lastProgress[TwoTaskGoal.id] == nil, "looking at the tools alone moves nothing")
        await office.macWoke()
        for _ in 0..<1500 where try office.store.goal(TwoTaskGoal.id)?.state != .readyToMerge {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(try office.store.goal(TwoTaskGoal.id)?.state == .readyToMerge)
        await rig.tearDown()
    }

    /// Only the runs `answers` takes are scripted; the others reach the CLI (here none, so they end as a crash).
    @Test func aRunWithoutAScriptedAnswerGoesToTheCLI() async throws {
        let paths = HQPaths(
            dataRoot: FileManager.default.temporaryDirectory.appending(path: "hq-answers/d"),
            workRoot: FileManager.default.temporaryDirectory.appending(path: "hq-answers/w"))
        let cli = CurrentCLI(answers: try TwoTaskGoal.planOnly(paths))
        func events(_ purpose: RunPurpose, _ cli: CurrentCLI) async -> [AgentEvent] {
            let request = RunRequest(
                goal: "g1", task: "t1", role: "ceo", purpose: purpose, prompt: "",
                workingDirectory: FileManager.default.temporaryDirectory)
            var all: [AgentEvent] = []
            for await event in cli.start(request, gate: OpenGate()).events { all.append(event) }
            return all
        }
        let missing = AgentEvent.unknown("HQ-CANARY-001: HQ can't find Claude Code.")
        #expect(await !events(.plan, cli).contains(missing))
        #expect(await events(.work, cli).contains(missing))
        #expect(await events(.plan, CurrentCLI()).contains(missing), "with no answers, as in the app")
    }

    struct OpenGate: ApprovalGate {
        func decide(_ request: DecisionRequest) async -> Decision { .allow }
    }
}

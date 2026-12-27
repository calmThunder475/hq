import Foundation
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Owner change 20 in a running goal: a main brain, who takes over at a plan's limit, and who only reads.
@Suite("The order of brains")
struct BrainOrderTests {
    typealias Ran = BrainRunTests.Ran
    static let writing: Set<String> = ["Bash", "Edit", "Write", "Skill", "WebSearch", "WebFetch"]

    /// A small goal whose leads only read, as one without Claude Code must be.
    static let small = Plan(
        size: .small, ui: false,
        tasks: [
            NotesGoal.task("t1", "content-writer", .build, [], "Write docs/draft.md.", makes: "docs/draft.md"),
            NotesGoal.task("t2", "marketing-manager", .review, ["t1"], "Review the draft.", makes: nil),
            NotesGoal.task("t3", "qa-engineer", .test, ["t1"], "Check the draft.", makes: nil),
        ])

    static func run(
        order: [Brain], claude: Bool = true, reserved: Bool = false, plan: Plan? = nil,
        limited: @escaping @Sendable (RunRequest) -> Bool = { _ in false }
    ) async throws -> Ran {
        let desk = Desk(try World()) { desk, request in
            guard let plan else { return NotesGoal.done(desk, request) }
            if request.purpose == .plan { return Desk.plan(plan) }
            if request.purpose == .work { desk.save("docs/draft.md") }
            return request.purpose == .work ? "Finished." : Desk.pass
        }
        let brains = BrainDesk(store: desk.world.store)
        try brains.change { settings in
            order.forEach { settings.turn($0, on: true) }
            settings.put(order)
        }
        brains.setReady(Set(order))
        brains.setClaudeWorks(claude)
        brains.setReserved(reserved)
        var config = NotesGoal.config(desk.world, router: true)
        config.brains = brains
        let adapter = BrainRunTests.Brained(desk: desk, isLimited: limited, limitsClaude: true)
        let orchestrator = desk.world.orchestrator(adapter, config: config)
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
        let progress = try await orchestrator.advance("g1")
        return Ran(desk: desk, orchestrator: orchestrator, brains: brains, progress: progress)
    }

    @Test func theOrderIsKeptAndEachServiceIsInItOnce() throws {
        var settings = BrainSettings()
        #expect(settings.main == .claudeCode && !settings.asked)
        settings.turn(.codex, on: true)
        settings.turn(.codex, on: true)
        settings.put([.local, .codex, .claudeCode, .codex])
        #expect(
            settings.order == [.codex, .local, .claudeCode], "one account per service, and a local model never leads")
        settings.roles["content-writer"] = .claudeCode
        settings.put([.codex])
        #expect(!settings.isOn(.claudeCode) && settings.roles.isEmpty)
        settings.turn(.codex, on: false)
        #expect(settings.order == [.claudeCode], "somebody is always the main one")
        let saved = try JSONDecoder().decode(BrainSettings.self, from: JSONEncoder().encode(settings))
        #expect(saved == settings)
    }

    /// What change 19 stored has no order: Claude Code stays the main one.
    @Test func olderSettingsGetAnOrder() throws {
        let old = #"{"turnedOn":["gemini","codex"],"roles":{"content-writer":"codex"}}"#
        let settings = try JSONDecoder().decode(BrainSettings.self, from: Data(old.utf8))
        #expect(settings.order == [.claudeCode, .codex, .gemini] && settings.roles == ["content-writer": .codex])
    }

    @Test func atTheMainBrainsLimitTasksMoveOnAndNewOnesComeBack() async throws {
        let ran = try await Self.run(
            order: [.claudeCode, .codex], limited: { $0.task == "t3" && $0.purpose == .work && $0.brain == .claudeCode }
        )
        guard case .readyToMerge = ran.progress else { Issue.record("\(ran.progress)"); return }
        #expect(ran.brains("t3") == [.claudeCode, .codex])
        let made = try #require(try ran.decisions().first { $0.choice == Card.goOn(.codex) })
        #expect(made.topic == .modelSize && made.question.hasPrefix("Claude Code reached its plan's limit."))
        #expect(ran.desk.sent("t3")[1].prompt.contains("Claude Code reached its plan's limit"))
        for request in ran.desk.sent where request.purpose != .work { #expect(request.brain == .claudeCode) }

        let desk = ran.brains, now = ran.desk.world.clock.now(), staff = RoleCardRunTests.staff
        desk.limit(.claudeCode, until: now.addingTimeInterval(600))
        func brain(_ now: Date) -> Brain {
            desk.first(
                of: desk.workers("content-writer", staff: staff, goal: nil, kept: nil, needsWeb: false), now: now)
        }
        #expect(brain(now) == .codex)
        #expect(brain(now.addingTimeInterval(6 * 3600)) == .claudeCode, "after the reset, back to the main one")
    }

    /// Nobody else can review while Claude Code is the main brain, so that waits for the reset.
    @Test func aReviewWaitsForClaudeCode() async throws {
        let ran = try await Self.run(
            order: [.claudeCode, .codex],
            limited: { $0.purpose == .qa && $0.brain == .claudeCode && $0.attempt == 1 && $0.resume == nil })
        guard case .readyToMerge = ran.progress else { Issue.record("\(ran.progress)"); return }
        #expect(ran.desk.sent.allSatisfy { $0.purpose == .work || $0.brain == .claudeCode })
        #expect(try ran.decisions().allSatisfy { $0.choice != Card.goOn(.codex) })
    }

    /// A person without Claude Code: the CEO and the reviewers have no tool that writes or runs anything.
    @Test(arguments: [Brain.codex, .gemini])
    func anotherMainBrainLeadsButOnlyReads(_ main: Brain) async throws {
        let ran = try await Self.run(order: [main], claude: false, plan: Self.small)
        guard case .readyToMerge = ran.progress else { Issue.record("\(ran.progress)"); return }
        #expect(ran.desk.sent.contains { $0.purpose == .work } && ran.desk.sent.count >= 4)
        #expect(ran.desk.sent.allSatisfy { $0.brain == main })
        let staff = RoleCardRunTests.staff
        for request in ran.desk.sent where request.purpose != .work || staff.brainLock(request.role) != nil {
            let limits = try #require(request.limits)
            #expect(Set(limits.tools).isDisjoint(with: Self.writing), "\(request.role): \(limits.tools)")
            #expect(!limits.worktreeWritable)
            #expect(limits.systemPrompt?.contains("In this run you only read") == true)
            let codex = CodexAdapter(
                executable: URL(filePath: "/x"),
                folders: CLIFolders(settings: URL(filePath: "/s"), logs: URL(filePath: "/l")),
                baseEnvironment: [:], redactor: Redactor())
            #expect(codex.arguments(for: request).contains("features.shell_tool=false"))
            #expect(!GeminiAdapter.policy(for: request).contains("write_file"))
        }
        for request in ran.desk.sent {
            let tools = Set(request.limits?.tools ?? [])
            #expect(tools.isDisjoint(with: Permission.web.tools), "nobody has the web")
        }
        #expect(RoleCardRunTests.staff.brainLock("ceo", main: main)?.contains(main.title) == true)
    }

    /// Codex can't open files without commands, so a reviewer gets the changes and documents from HQ.
    @Test func aReviewerOnCodexIsGivenWhatToRead() async throws {
        let ran = try await Self.run(order: [.codex, .claudeCode], plan: Self.small)
        let review = try #require(ran.desk.sent.last { $0.purpose == .qa || $0.purpose == .review })
        #expect(review.brain == .codex && review.prompt.contains("## What you read"))
        #expect(review.prompt.contains("### Changes") && review.prompt.contains("### Files"))
        #expect(review.prompt.contains("### docs/draft.md"))
        let work = ran.desk.sent.first { $0.purpose == .work && $0.brain == .codex && $0.role == "content-writer" }
        #expect(work?.prompt.contains("## What you read") == false)
    }

    @Test func aReadingRunThatWritesIsStopped() {
        let reads: Set<String> = ["Read", "Grep", "Glob"]
        for tool in ["Bash", "Edit", "Write", "WebSearch"] {
            #expect(BrainFence.forbids(tool, on: .codex, allowed: reads))
            #expect(!BrainFence.forbids(tool, on: .claudeCode, allowed: reads), "HQ's hooks decide there")
        }
        #expect(!BrainFence.forbids("Bash", on: .codex, allowed: ["Read", "Bash"]))
        #expect(BrainFence.forbids("Bash", on: .local) && !BrainFence.forbids("Read", on: .codex, allowed: reads))
        #expect(BrainFence.tools(["Read", "Write", "Bash", "WebFetch"], on: .local, .work) == ["Read", "Write"])
    }

    /// Planning moves on too: a person whose main plan is used up still gets a plan.
    @Test func aPlanIsMadeOnTheNextBrain() async throws {
        let ran = try await Self.run(
            order: [.codex, .gemini], claude: false, plan: Self.small,
            limited: { $0.purpose == .plan && $0.brain == .codex })
        #expect(ran.desk.sent.filter { $0.purpose == .plan }.map(\.brain).prefix(2) == [.codex, .gemini])
        #expect(try ran.desk.world.store.tasks(goal: "g1").isEmpty == false)
    }

    /// Only the owner's part of the Claude plan is left: planning waits for it, and work goes to the next brain.
    @Test func theOwnersPartOfThePlanIsKept() async throws {
        let ran = try await Self.run(order: [.claudeCode, .codex], reserved: true)
        guard case .startsPaused = ran.progress else { Issue.record("\(ran.progress)"); return }
        #expect(ran.desk.sent.isEmpty)
        let desk = ran.brains, now = ran.desk.world.clock.now(), staff = RoleCardRunTests.staff
        #expect(
            desk.first(
                of: desk.workers("content-writer", staff: staff, goal: nil, kept: nil, needsWeb: false), now: now)
                == .codex)
        #expect(
            desk.waitsForReserve(
                desk.workers("tech-lead", staff: staff, goal: nil, kept: nil, needsWeb: false), now: now))
    }

    /// The local model's own runs, and the desk's for everybody else.
    struct WithLocal: AgentAdapter {
        let desk: Desk
        let local: LocalAdapter
        func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
            request.brain == .local ? local.start(request, gate: gate) : desk.start(request, gate: gate)
        }
    }

    /// The whole way on a stand-in runner, through HQ's real gate: the local model writes, Claude Code plans and reviews.
    @Test func aLocalModelDoesATaskUnderHQsGate() async throws {
        let desk = Desk(try World()) { _, request in request.purpose == .plan ? Desk.plan(Self.small) : Desk.pass }
        let draft = desk.world.paths.scratch.appending(path: "g1/docs/draft.md").path
        let runner = try StandInRunner { _, body in
            guard case .array(let messages)? = body["messages"] else { return nil }
            return messages.contains { "\($0)".contains("tool_name") }
                ? StandInRunner.says("Saved the draft.")
                : StandInRunner.wants("write_file", ["path": .string(draft), "content": "A draft."])
        }
        defer { runner.stop() }
        let brains = BrainDesk(store: desk.world.store)
        try brains.change {
            $0.turn(.local, on: true)
            $0.roles["content-writer"] = .local
        }
        brains.setReady([.local])
        var config = NotesGoal.config(desk.world, router: true)
        config.brains = brains
        let local = LocalAdapter(runner: LocalRunner(port: runner.port), model: "tools:7b", redactor: Redactor())
        let orchestrator = desk.world.orchestrator(WithLocal(desk: desk, local: local), config: config)
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
        let progress = try await orchestrator.advance("g1")
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(try String(contentsOfFile: draft, encoding: .utf8) == "A draft.")
        #expect(desk.sent.allSatisfy { $0.brain == .claudeCode && $0.task != "t1" || $0.purpose != .work })
        let rows = try desk.world.store.read { try SessionRecord.fetchAll($0) }
        #expect(rows.filter { $0.brain == .local }.map(\.taskId) == ["t1"])
    }
}

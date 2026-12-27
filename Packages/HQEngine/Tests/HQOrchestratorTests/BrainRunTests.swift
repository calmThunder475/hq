import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Owner change 19 in a running goal: who works on which brain, and what happens when a plan is used up.
@Suite("Brains in a goal")
struct BrainRunTests {
    /// The desk's runs as another brain's CLI would tell them.
    struct Brained: AgentAdapter {
        let desk: Desk
        var isLimited: @Sendable (RunRequest) -> Bool = { _ in false }
        var uses: String?
        /// Claude Code tells of its limit in an event of its own.
        var limitsClaude = false

        func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
            let run = desk.start(request, gate: gate)
            guard request.brain != .claudeCode || (limitsClaude && isLimited(request)) else { return run }
            let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
            let isLimited = isLimited(request), uses = uses
            Task {
                for await event in run.events {
                    switch event {
                    case .initialized(var info) where request.brain != .claudeCode:
                        info.permissionMode = request.brain.rawValue
                        info.tools = []
                        info.sandboxEnabled = nil
                        continuation.yield(.initialized(info))
                        if let uses { continuation.yield(.toolStart(id: "1", name: uses, summary: "")) }
                    case .result(var result) where isLimited:
                        PlanLimit.events("You’ve hit your usage limit. Try again at 11:00 PM.")
                            .forEach { continuation.yield($0) }
                        result.isError = true
                        continuation.yield(.result(result))
                    default: continuation.yield(event)
                    }
                }
                continuation.finish()
            }
            return AgentRun(sessionID: run.sessionID, events: events) { run.stop() }
        }
    }

    struct Ran {
        let desk: Desk
        let orchestrator: Orchestrator
        let brains: BrainDesk
        let progress: GoalProgress

        func brains(_ task: String, _ purpose: RunPurpose = .work) -> [Brain] { desk.sent(task, purpose).map(\.brain) }
        func decisions() throws -> [DecisionRecord] { try desk.world.store.decisions() }
    }

    static func run(
        goal: Brain? = nil, asks: Bool = false, limited: @escaping @Sendable (RunRequest) -> Bool = { _ in false },
        uses: String? = nil, choose: (inout BrainSettings) -> Void = { _ in }
    ) async throws -> Ran {
        let desk = Desk(try World()) { NotesGoal.done($0, $1) }
        let store = desk.world.store
        let brains = BrainDesk(store: store)
        try brains.change {
            $0.turn(.codex, on: true)
            $0.turn(.gemini, on: true)
            choose(&$0)
        }
        brains.setReady([.codex, .gemini])
        if asks {
            var rights = DecisionRights()
            rights.ask(.init(topic: .modelSize))
            try store.setDecisionRights(rights)
        }
        var config = NotesGoal.config(desk.world, router: true)
        config.brains = brains
        let orchestrator = desk.world.orchestrator(Brained(desk: desk, isLimited: limited, uses: uses), config: config)
        try await orchestrator.createGoal(
            id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none, brain: goal)
        let progress = try await orchestrator.advance("g1")
        return Ran(desk: desk, orchestrator: orchestrator, brains: brains, progress: progress)
    }

    @Test func aRoleWorksOnItsBrainAndItsReviewsDont() async throws {
        let ran = try await Self.run(choose: { $0.roles["content-writer"] = .codex })
        guard case .readyToMerge = ran.progress else { Issue.record("\(ran.progress)"); return }
        #expect(ran.brains("t3") == [.codex])
        #expect(Set(ran.desk.sent.filter { $0.task != "t3" || $0.purpose != .work }.map(\.brain)) == [.claudeCode])
        let work = try #require(ran.desk.sent("t3").first)
        #expect(work.route == nil && work.limits?.model == nil, "a Claude model means nothing to Codex")
        #expect(work.limits?.systemPrompt?.contains("You have no internet") == true)
        let rows = try ran.desk.world.store.read { try SessionRecord.fetchAll($0) }
        #expect(rows.filter { $0.brain == .codex }.map(\.taskId) == ["t3"])
    }

    /// The CEO and the reviewers can't be switched, whatever is stored, and neither can work that needs the web.
    @Test func aGoalsBrainLeavesTheCEOTheReviewersAndTheWebAlone() async throws {
        let ran = try await Self.run(
            goal: .gemini,
            choose: {
                for card in RoleCardRunTests.staff.cards.values where !card.permissions.contains(.web) {
                    $0.roles[card.role] = .codex
                }
            })
        guard case .readyToMerge = ran.progress else { Issue.record("\(ran.progress)"); return }
        for request in ran.desk.sent where request.brain != .claudeCode {
            #expect(RoleCardRunTests.staff.brainLock(request.role) == nil && request.purpose == .work)
            #expect(request.brain == .gemini, "the goal's brain comes before the role's")
            let tools = Set(request.limits?.tools ?? [])
            #expect(tools.isDisjoint(with: ["WebSearch", "WebFetch", "Bash", "Skill"]), "\(tools)")
            #expect(request.limits?.allowedDomains == [] && request.limits?.pluginDirs == [])
        }
        #expect(ran.brains("t1") == [.claudeCode], "its research needs the web")
        #expect(ran.brains("t3") == [.gemini] && ran.brains("t7") == [.claudeCode])
        #expect(RoleCardRunTests.staff.brainLock("ceo") != nil && RoleCardRunTests.staff.brainLock("tech-lead") != nil)
        #expect(RoleCardRunTests.staff.brainLock("qa-engineer") != nil)
    }

    @Test func aBrainThatIsntReadyIsNeverUsed() async throws {
        let store = try World().store
        let brains = BrainDesk(store: store), staff = RoleCardRunTests.staff
        try brains.change { $0.roles["content-writer"] = .codex }
        func brain() -> Brain {
            brains.first(
                of: brains.workers("content-writer", staff: staff, goal: nil, kept: nil, needsWeb: false),
                now: store.now())
        }
        brains.setReady([.codex])
        #expect(brain() == .claudeCode && brains.ready == [.claudeCode], "ready, but never turned on")
        try brains.change { $0.turn(.codex, on: true) }
        #expect(brain() == .codex)
        brains.setReady([])
        #expect(brain() == .claudeCode)
        #expect(BrainDesk(store: store).settings == brains.settings, "the choice is kept")
        try brains.change { $0.turn(.codex, on: false) }
        #expect(brains.settings.roles.isEmpty)
    }

    @Test func atAPlansLimitTheCEOMovesTheTaskToClaudeCode() async throws {
        let ran = try await Self.run(
            limited: { $0.task == "t3" }, choose: { $0.roles["content-writer"] = .codex })
        guard case .readyToMerge = ran.progress else { Issue.record("\(ran.progress)"); return }
        #expect(ran.brains("t3") == [.codex, .claudeCode])
        let second = ran.desk.sent("t3")[1]
        #expect(second.resume == nil && second.prompt.contains("Codex reached its plan's limit"))
        let made = try #require(try ran.decisions().first { $0.choice == Card.goOn(.claudeCode) })
        #expect(made.topic == .modelSize && made.question.hasPrefix("Codex reached its plan's limit."))
        #expect(try ran.desk.world.store.read { try QuestionRecord.fetchCount($0) } == 0)
    }

    @Test(arguments: [(Card.goOn(.claudeCode), Brain.claudeCode), (Card.waitForReset, .codex)])
    func theOwnerIsAskedWhenTheyWantToBe(_ answer: String, _ brain: Brain) async throws {
        let ran = try await Self.run(
            asks: true, limited: { $0.task == "t3" && $0.attempt == 1 && $0.resume == nil },
            choose: { $0.roles["content-writer"] = .codex })
        #expect(ran.progress == .waiting(["t3": .blocked(.question)]))
        let card = try #require(try ran.desk.world.store.read { try QuestionRecord.fetchOne($0) })
        #expect(card.kind == Card.brainKind && card.recommended == Card.goOn(.claudeCode))
        let before = ran.desk.world.clock.now()
        try await ran.orchestrator.answerQuestion(card.id, answer: answer)
        let progress = try await ran.orchestrator.advance("g1")
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(ran.brains("t3") == [.codex, brain])
        if brain == .codex { #expect(ran.desk.world.clock.now().timeIntervalSince(before) > 600, "it slept") }
    }

    @Test(arguments: ["WebSearch", "mcp__x__y"])
    func aToolItCantHaveStopsTheRun(_ tool: String) async throws {
        let ran = try await Self.run(uses: tool, choose: { $0.roles["content-writer"] = .codex })
        #expect(ran.progress == .waiting(["t3": .blocked(.hooks)]))
    }
}

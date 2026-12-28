import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

public struct OrchestratorConfig: Sendable {
    /// Live agent processes at once. Raising it above 3 needs 🛑 gate 4, so the orchestrator clamps it.
    public var concurrencyCap: Int
    /// Review or QA rounds before the CEO decides or asks the owner (brief §4.5).
    public var maxReviewRounds = 3
    /// The most tokens one decision meeting may use before the CEO sends the owner what was said so far.
    public var meetingTokenBudget = 150_000
    /// Fresh retries after a crash or an error result.
    public var maxCrashRetries = 2
    public var hiredRoles: Set<String>
    /// Who has each role, permanent employees first. Nil: no staff list, so a role does as much at once as the cap lets.
    public var employees: [String: [String]]?
    /// The tools each kind of run must report in `system/init` (the handshake, S3).
    public var tools: [RunPurpose: Set<String>]
    public var timeouts = Timeouts.standard
    /// The role cards and handbook; a run whose role has a card gets its tools, model and prompt (M4).
    public var staff: StaffLibrary {
        get { brains.map { cards.fitted(main: $0.main, hasWeb: $0.hasWeb) } ?? cards }
        set { cards = newValue }
    }
    private var cards = StaffLibrary()
    /// HQ's plugin view of the installed gstack; nil when gstack isn't installed (every phase uses the fallback).
    public var gstack: GstackPlugin?
    /// Picks each run's model and effort; nil keeps every role card's own model.
    public var router: ModelRouter?
    /// A goal that needs the web asks the owner once. The app turns it on; without it the role card alone decides.
    public var asksAboutWeb = false
    /// Which brain each run gets; nil keeps everything on Claude Code.
    public var brains: BrainDesk?
    /// Times a silent planning run. Real time even where a test runs the engine on virtual time.
    public var watchClock: any EngineClock = SystemClock()

    public static let readTools: Set<String> = ["Read", "Grep", "Glob"]
    public static let workTools: Set<String> = ["Read", "Grep", "Glob", "Edit", "Write", "Bash"]
    public static let gateFourCap = 3

    public init(
        concurrencyCap: Int = 3,
        hiredRoles: Set<String> = ["ceo", "product-manager", "tech-lead", "backend-developer", "qa-engineer"]
    ) {
        self.concurrencyCap = min(max(concurrencyCap, 1), Self.gateFourCap)
        self.hiredRoles = hiredRoles
        tools = [
            .plan: Self.readTools, .review: Self.readTools, .meeting: Self.readTools, .canary: Self.readTools,
            .work: Self.workTools, .qa: Self.workTools,
        ]
    }
}

/// A plan the CEO couldn't produce: shown to the owner as a problem card with the reply or the issue list.
public struct PlanProblem: Sendable, Equatable {
    public var title: String
    /// The CEO's reply verbatim (refusal, empty) or the validation issues, one per line.
    public var detail: String
}

/// Where a goal stands after `advance`.
public enum GoalProgress: Sendable, Equatable {
    case problem(PlanProblem)
    case awaitingPlanApproval
    /// Tasks waiting on the owner (approval, question, decision, hooks, git), by id.
    case waiting([String: TaskState])
    /// Its work starts when this goal is merged.
    case waitingForGoal(String)
    case budgetPaused
    case failed([String])
    case readyToMerge(Report)
    /// HQ knows this project now, or what changed in it; the goal closed itself.
    case onboarded(String)
    /// Database writes are failing: new starts are paused until a probe write succeeds.
    case databasePaused(StoreBanner)
    /// New starts are paused for the whole office (the CLI canary failed, the hook listener is down); running
    /// tasks carry on.
    case startsPaused(String)
}

public enum OrchestratorError: Error, Equatable, CustomStringConvertible {
    case unknownGoal(String)
    case unknownApproval(String)
    case unknownQuestion(String)
    case notAnswerable(String)
    case alreadyAdvancing(String)
    /// The task isn't on a git error card, or its retries are used up.
    case noRetry(String)
    /// `demo` belongs to the bundled demo goal (`startDemo`).
    case reservedGoal(String)
    /// Merge or Discard on a goal that isn't ready for it.
    case notMergeable(String)
    /// Merging into one of the owner's folders takes the choice in its own sheet (owner change 23).
    case ownerMergeLater(String)
    /// HQ's commit left changes behind in a task's worktree.
    case uncommitted(String)
    /// The CEO may never decide this.
    case ownersCall(DecisionTopic)
    /// A CEO decision that has taken effect, or whose goal has moved on.
    case tooLate

    public var description: String {
        switch self {
        case .unknownGoal(let id): "HQ-ORCH-001: no goal \(id)"
        case .unknownApproval(let id): "HQ-ORCH-002: no approval \(id)"
        case .unknownQuestion(let id): "HQ-ORCH-003: no question \(id)"
        case .notAnswerable(let id): "HQ-ORCH-004: \(id) was already answered"
        case .alreadyAdvancing(let id): "HQ-ORCH-005: goal \(id) is already running"
        case .noRetry(let id): "HQ-ORCH-006: \(id) can't be retried"
        case .reservedGoal(let id): "HQ-ORCH-007: the goal name \(id) is reserved for the demo goal"
        case .notMergeable(let id): "HQ-ORCH-008: goal \(id) has no Report waiting for Merge or Discard"
        case .ownerMergeLater(let id):
            "HQ-ORCH-009: goal \(id) works in one of your projects; choose in its Merge sheet how to bring it in"
        case .uncommitted(let id): "HQ-ORCH-010: task \(id) still has uncommitted changes after HQ's commit"
        case .ownersCall(let topic): "HQ-ORCH-011: only the owner decides this: \(topic.title)"
        case .tooLate: "HQ-ORCH-012: this decision has already taken effect, so it can't be overturned"
        }
    }
}

/// Runs goals: the CEO's plan, the task graph (at most `concurrencyCap` live runs), the review and QA loops,
/// merges into the goal branch and the Report. Owner answers come in through `answer…` and the next `advance`.
public actor Orchestrator {
    let store: HQStore
    let git: HQGit
    let adapter: any AgentAdapter
    let gate: OwnerGate
    let clock: any EngineClock
    var config: OrchestratorConfig
    /// The roles the CEO plans with.
    nonisolated public let hiredRoles: Set<String>
    let commands: any CommandRunner
    /// Goals with an `advance` in progress; a second one would run the same tasks twice.
    var advancing: Set<String> = []
    let live = LiveRuns()
    let health = StoreHealth()
    /// One wake time for every goal on this orchestrator's brain.
    let limits = AccountLimit()
    /// The working slots all goals share.
    nonisolated public let slots: WorkSlots
    /// Why new starts are paused for the whole office, if they are.
    var startsPausedReason: String?

    /// `gate` is shared with the hook listener in the app; tests and the fake let the orchestrator make its own.
    public init(
        store: HQStore, git: HQGit, adapter: any AgentAdapter, clock: any EngineClock,
        config: OrchestratorConfig = OrchestratorConfig(),
        commands: any CommandRunner = DeferredCommands(), gate: OwnerGate? = nil
    ) {
        self.store = store
        self.git = git
        self.adapter = adapter
        self.clock = clock
        self.config = config
        hiredRoles = config.hiredRoles
        self.commands = commands
        slots = WorkSlots(cap: config.concurrencyCap, clock: clock, staff: config.employees)
        self.gate = gate ?? OwnerGate(store: store, redactor: store.redactor)
    }

    /// The owner changed a role card or the handbook: every run that starts from now on uses the new one, except the
    /// tasks of a goal that is moving right now, which take it up when that goal next moves.
    public func setStaff(_ staff: StaffLibrary) { config.staff = staff }

    /// After an upgrade: the new version's skills, from the next run on.
    public func setGstack(_ plugin: GstackPlugin?) { config.gstack = plugin }

    /// Pauses (with a reason) or resumes new starts for every goal. Running tasks are not stopped.
    public func pauseNewStarts(_ reason: String?) async {
        startsPausedReason = reason
        if reason != nil { await slots.withdraw() }
    }

    // MARK: Goals

    @discardableResult
    public func createGoal(
        id: String, title: String, prompt: String, kind: WorkspaceKind, source: URL? = nil,
        budget: GoalBudget = GoalBudget(), project: String = "default", brain: Brain? = nil
    ) throws -> GoalRecord {
        guard id != DemoGoal.id else { throw OrchestratorError.reservedGoal(id) }
        let now = store.now()
        var goal = GoalRecord(
            id: id, title: title, prompt: prompt, project: project, workspaceKind: kind, workspacePath: source?.path,
            budgetToolCalls: budget.toolCalls, budgetTokens: budget.tokens, createdAt: now, updatedAt: now)
        goal.brain = brain
        return try insert(goal)
    }

    func insert(_ goal: GoalRecord) throws -> GoalRecord {
        try store.write { db in try goal.insert(db) }
        try note(goal: goal.id, "goal.created", ["title": .string(goal.title)])
        return goal
    }

    /// Moves the goal as far as it can go without the owner, then says where it stopped.
    public func advance(_ id: String) async throws -> GoalProgress {
        guard advancing.insert(id).inserted else { throw OrchestratorError.alreadyAdvancing(id) }
        defer { advancing.remove(id) }
        if let banner = health.current { return .databasePaused(banner) }
        if let reason = startsPausedReason { return .startsPaused(reason) }
        do {
            var progress = try await step(id)
            if let banner = health.current { progress = .databasePaused(banner) }
            try recordAdvanced(id, progress)
            return progress
        } catch let error as StoreError {
            health.report(error, paths: git.paths)
            if let banner = health.current { return .databasePaused(banner) }
            throw error
        }
    }

    func step(_ id: String) async throws -> GoalProgress {
        let goal = try load(id)
        switch goal.state {
        case .planning:
            if let desk = config.brains, desk.waitsForReserve(desk.leads, now: store.now()) {
                return .startsPaused("Only your part of the Claude plan is left")
            }
            return try await planning(goal)
        case .awaitingApproval: return .awaitingPlanApproval
        case .budgetPaused: return .budgetPaused
        case .readyToMerge, .merged:
            guard let json = goal.reportJson, let report = try? Self.decoder.decode(Report.self, from: Data(json.utf8))
            else { return .failed([]) }
            return .readyToMerge(report)
        case .discarded, .failed: return .failed([])
        case .running:
            if let held = try holdForGoal(goal) { return held }
            return try await runGraph(goal)
        }
    }

    public func approvePlan(_ id: String) throws {
        try allowWeb(withPlanOf: try load(id))
        try setGoal(id) { $0.state = .running }
        try note(goal: id, "plan.approved", [:])
        try record(OwnerDecision(action: .approvePlan), goal: id)
    }

    // MARK: Helpers

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    func goalRepo(_ goal: GoalRecord) throws -> GoalRepo {
        // The caller's record may be from before the repo was made.
        if let json = try goal.repoJson ?? load(goal.id).repoJson {
            return try Self.decoder.decode(GoalRepo.self, from: Data(json.utf8))
        }
        if goal.workspaceKind != .none { try git.clearLeftover(goal: goal.id) }
        let repo = try git.prepare(
            goal: goal.id, kind: goal.workspaceKind, source: goal.workspacePath.map { URL(filePath: $0) },
            workRepo: goal.id == DemoGoal.id ? git.paths.demo : nil, base: try baseRepo(goal))
        let json = String(bytes: try JSONEncoder().encode(repo), encoding: .utf8)
        try setGoal(goal.id) { $0.repoJson = json }
        return repo
    }

    func load(_ id: String) throws -> GoalRecord {
        guard let goal = try store.goal(id) else { throw OrchestratorError.unknownGoal(id) }
        return goal
    }

    func setGoal(_ id: String, _ change: @Sendable (inout GoalRecord) -> Void) throws {
        let now = store.now()
        try store.write { db in
            guard var goal = try GoalRecord.fetchOne(db, key: id) else { throw OrchestratorError.unknownGoal(id) }
            change(&goal)
            goal.updatedAt = now
            try goal.update(db)
        }
    }

    func note(goal: String?, task: String? = nil, _ kind: String, _ payload: [String: JSONValue]) throws {
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: kind, payload: JSONValue.object(payload).encodedString, goalId: goal,
                taskId: task))
    }
}

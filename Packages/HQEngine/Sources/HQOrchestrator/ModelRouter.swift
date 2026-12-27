import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore
import Synchronization

/// A pin or model the router won't take.
public enum RouterError: Error, Equatable, CustomStringConvertible {
    case belowFloor(model: String, floor: ModelTier, kind: WorkKind)
    case unknownModel(String)

    public var description: String {
        switch self {
        case .belowFloor(let model, let floor, let kind):
            "HQ-ROUTE-001: \(model) is below the \(floor.name) floor for \(kind.words). "
                + "Pick a \(floor.name) model, or change the floor first."
        case .unknownModel(let model): "HQ-ROUTE-002: Claude Code doesn't offer \(model)"
        }
    }
}

/// Something HQ tells the owner in the Inbox that needs no answer.
public struct OwnerNotice: Sendable, Equatable, Codable, Identifiable {
    public var id: String
    public var text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// The office's model router: the CLI's model list, the owner's settings, the usage window and past results,
/// asked before every run. The rules themselves are `RoutingRules`.
public final class ModelRouter: Sendable {
    let store: HQStore

    private struct State {
        var catalog: ModelCatalog
        var settings: RouterSettings
        /// Set while a usage window is nearly spent.
        var nearUntil: Date?
    }
    private let state: Mutex<State>

    static let settingsKey = "router.settings"
    static let catalogKey = "router.catalog"
    static let noticeKey = "router.notice"
    /// The last `UsageWindow`, for the quota reserve; it outlives a relaunch.
    public static let windowKey = "usage.window"

    public init(
        store: HQStore, settings: RouterSettings? = nil, catalog: ModelCatalog? = nil,
        mode: RouterSettings.Mode = .routed
    ) {
        self.store = store
        let kept = (try? Self.load(RouterSettings.self, Self.settingsKey, store)) ?? nil
        let read = (try? Self.load(ModelCatalog.self, Self.catalogKey, store)) ?? nil
        var settings = settings ?? kept ?? RouterSettings()
        settings.mode = mode
        state = Mutex(State(catalog: catalog ?? read ?? .aliases, settings: settings))
    }

    public var catalog: ModelCatalog { state.withLock { $0.catalog } }
    public var settings: RouterSettings { state.withLock { $0.settings } }

    /// Keeps the list the CLI just gave; a failed read keeps the last one.
    public func update(catalog: ModelCatalog) throws {
        try save(catalog, Self.catalogKey)
        state.withLock { $0.catalog = catalog }
    }

    // MARK: The owner's settings

    public func setModel(_ model: String?, for tier: ModelTier) throws {
        try check(model: model)
        try change { $0.models[tier] = model }
    }

    public func setEffort(_ effort: Effort, for tier: ModelTier) throws { try change { $0.efforts[tier] = effort } }

    /// Nil takes the floor away.
    public func setFloor(_ tier: ModelTier?, for kind: WorkKind) throws { try change { $0.floors[kind] = tier } }

    /// Adds or replaces a pin. A pin below a floor its target always meets is refused; where a target does mixed
    /// work (the CEO's decision cards), the floor holds for those runs and the task card says so.
    public func pin(_ pin: ModelPin) throws {
        try check(model: pin.model)
        if let kind = try alwaysFloored(pin), let floor = settings.floors[kind],
            (catalog.tier(of: pin.model) ?? .small) < floor
        {
            throw RouterError.belowFloor(model: catalog.name(pin.model), floor: floor, kind: kind)
        }
        try change { settings in
            settings.pins.removeAll { $0.id == pin.id }
            settings.pins.append(pin)
        }
    }

    public func unpin(_ id: String) throws { try change { $0.pins.removeAll { $0.id == id } } }

    private func check(model: String?) throws {
        if let model, catalog.model(model) == nil { throw RouterError.unknownModel(model) }
    }

    /// The floored kind of work a pin's target always does, if any.
    private func alwaysFloored(_ pin: ModelPin) throws -> WorkKind? {
        switch pin.scope {
        case .project: return nil
        case .employee: return pin.target == "security-engineer" ? .securityReview : nil
        case .task:
            let parts = pin.target.split(separator: "/").map(String.init)
            guard parts.count == 2, let goal = try store.goal(parts[0]),
                let json = goal.planJson, let plan = try? JSONDecoder().decode(Plan.self, from: Data(json.utf8)),
                let task = plan.tasks.first(where: { $0.id == parts[1] })
            else { return nil }
            let work = WorkClassifier.work(
                task, purpose: TaskPipeline.firstPurpose(task), goalSize: plan.size,
                realProject: goal.workspaceKind != .none, diff: nil)
            return settings.floors[work.kind] == nil ? nil : work.kind
        }
    }

    private func change(_ body: (inout RouterSettings) -> Void) throws {
        var next = settings
        body(&next)
        try save(next, Self.settingsKey)
        let stored = next
        state.withLock { $0.settings = stored }
    }

    // MARK: The usage window

    /// Follows a run's usage reports. The first one past the owner's threshold puts a notice in the Inbox.
    public func observe(_ limit: RateLimit) throws {
        let now = store.now()
        let near = limit.status != "allowed" || (limit.utilization ?? 0) >= settings.nearLimit
        let until = limit.resetsAt.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(3600)
        let window = UsageWindow(used: limit.utilization, isWarning: limit.status != "allowed", until: until)
        if try store.setting(UsageWindow.self, Self.windowKey) != window {
            try store.setSetting(window, Self.windowKey)
        }
        let began = state.withLock { state -> Bool in
            let was = state.nearUntil.map { $0 > now } ?? false
            state.nearUntil = near ? until : nil
            return near && !was
        }
        guard began else { return }
        let share = limit.utilization.map { " (\(Int(($0 * 100).rounded()))% used)" } ?? ""
        let text = """
            You're near your Claude usage limit\(share). Until it resets, everyday work goes to smaller models. \
            Security reviews, final reviews and decision cards keep their size.
            """
        try save(OwnerNotice(id: "near-limit-\(Int(until.timeIntervalSince1970))", text: text), Self.noticeKey)
    }

    public var nearLimit: Bool {
        let now = store.now()
        return state.withLock { $0.nearUntil.map { $0 > now } ?? false }
    }

    public func notices() throws -> [OwnerNotice] {
        try Self.load(OwnerNotice.self, Self.noticeKey, store).map { [$0] } ?? []
    }

    public func dismissNotice() throws {
        try store.write { db in
            try db.execute(sql: "DELETE FROM settings WHERE key = ?", arguments: [Self.noticeKey])
        }
    }

    // MARK: Routing

    func route(_ request: RunRequest, work: Work, cardModel: String?) throws -> ModelRoute {
        let project = try store.goal(request.goal)?.project ?? "default"
        var input = RoutingInput(
            work: work, employee: request.role, project: project, task: "\(request.goal)/\(request.task)",
            cardModel: cardModel)
        input.context = request.prompt.count
        input.nearLimit = nearLimit
        input.history = try history(role: request.role, project: project, kind: work.kind)
        if request.purpose == .work { input.raised = try raised(goal: request.goal, task: request.task) }
        let fresh = RoutingRules.route(input, settings: settings, catalog: catalog)
        // A resumed session stays on its model, unless a pin or a step up says otherwise.
        guard let session = request.resume?.sessionID, !fresh.pinned, let last = try lastRoute(cli: session),
            !last.pinned, last.tier >= (input.raised?.tier ?? .small),
            last.tier >= (settings.floors[work.kind] ?? .small), catalog.model(last.model) != nil
        else { return fresh }
        return last
    }

    /// What a task that hasn't started would run on now, for its card.
    public func expected(_ task: PlanTask, plan: Plan, goal: GoalRecord, cardModel: String?) throws -> ModelRoute {
        let purpose = TaskPipeline.firstPurpose(task)
        let work = WorkClassifier.work(
            task, purpose: purpose, goalSize: plan.size, realProject: goal.workspaceKind != .none, diff: nil)
        let request = RunRequest(
            goal: goal.id, task: task.id, role: TaskPipeline.role(task, purpose), purpose: purpose, prompt: "",
            workingDirectory: store.paths.scratch)
        return try route(request, work: work, cardModel: cardModel)
    }

    private func lastRoute(cli session: String) throws -> ModelRoute? {
        try store.read { db in
            try SessionRecord.filter(Column("cli_session_id") == session && Column("route_json") != nil)
                .order(Column("rowid").desc).fetchOne(db)
        }?.route
    }

    /// The last step up recorded for a task.
    func raised(goal: String, task: String) throws -> (tier: ModelTier, why: String)? {
        let event = try store.read { db in
            try EventRecord.filter(
                Column("goal_id") == goal && Column("task_id") == task
                    && [Self.stepUpKind, TaskPipeline.replannedKind, Orchestrator.restartedKind].contains(
                        Column("kind"))
            ).order(Column("seq").desc).fetchOne(db)
        }
        // A task the CEO re-planned, or HQ restarted, since then starts at its own size again.
        guard let event, event.kind == Self.stepUpKind,
            let fields = try? JSONDecoder().decode([String: String].self, from: Data(event.payload.utf8)),
            let tier = fields["to"].flatMap(ModelTier.init(rawValue:))
        else { return nil }
        return (tier, fields["why"] ?? "it needed a bigger model")
    }

    static let stepUpKind = "router.step_up"

    // MARK: Results

    func history(role: String, project: String, kind: WorkKind) throws -> [FirstTry] {
        try store.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT tier, passed FROM route_results WHERE role = ? AND project = ? AND kind = ? ORDER BY id
                    """, arguments: [role, project, kind.rawValue]
            ).compactMap { row in
                ModelTier(rawValue: row["tier"]).map { FirstTry(tier: $0, passed: row["passed"]) }
            }
        }
    }

    /// Records a task's first QA verdict once, against the model its first work run used. Pinned runs teach nothing.
    func recordFirstTry(goal: GoalRecord, task: String, role: String, passed: Bool) throws {
        let first = try store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task && Column("purpose") == "work"
                    && Column("route_json") != nil
            ).order(Column("rowid")).fetchOne(db)
        }
        guard let route = first?.route, !route.pinned else { return }
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: """
                    INSERT OR IGNORE INTO route_results
                      (goal_id, task_id, role, project, kind, tier, passed, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                arguments: [
                    goal.id, task, role, goal.project, route.kind.rawValue, route.tier.rawValue, passed, now,
                ])
        }
    }

    // MARK: Storage

    private func save(_ value: some Encodable, _ key: String) throws { try store.setSetting(value, key) }

    private static func load<Value: Decodable>(_ type: Value.Type, _ key: String, _ store: HQStore) throws -> Value? {
        try store.setting(type, key)
    }
}

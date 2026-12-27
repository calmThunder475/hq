import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// The web, for the roles whose card has it (trial finding 25c). Claude Code's own search and page reading, on the
/// owner's subscription: no account and no key. The plan says which tasks need it, and the owner is asked once.
extension Orchestrator {
    /// Settings → Approvals. True: the CEO allows it, for reading, and no goal asks.
    nonisolated public func webAlwaysAllowed() -> Bool { (try? store.decisionRights())?.ceoDecides(.web) == true }
    nonisolated public func setWebAlwaysAllowed(_ allowed: Bool) throws {
        var rights = try store.decisionRights()
        rights.hand(.web, toCEO: allowed)
        try store.setDecisionRights(rights)
    }

    /// The plan's tasks that need the web and whose role may use it.
    public static func webTasks(_ plan: Plan, staff: StaffLibrary) -> [PlanTask] {
        plan.tasks.filter {
            staff.cards[$0.role]?.permissions.contains(.web) == true && PlanValidator.webNeed($0) != nil
        }
    }

    /// Tasks that wait for the owner's answer about the web. The first time, this files the one card for the goal;
    /// everything that doesn't need the web goes on meanwhile.
    func heldForWeb(_ goal: GoalRecord, plan: Plan) throws -> Set<String> {
        guard config.asksAboutWeb else { return [] }
        let card = try store.webCard(goal: goal.id)
        guard card == nil || card?.state == "pending" else { return [] }
        let done = Set(try store.tasks(goal: goal.id).filter { $0.taskState == .done }.map(\.id))
        let tasks = Self.webTasks(plan, staff: config.staff).filter { !done.contains($0.id) }
        guard !tasks.isEmpty else { return [] }
        if card == nil, webAlwaysAllowed() {
            try allowWebForCEO(goal, tasks)
            return []
        }
        if card == nil {
            let now = store.now()
            let redactor = store.redactor
            try store.write { db in
                try Card.web(tasks).redacted(redactor).insert(
                    db, goal: goal.id, task: Card.webKind, session: "", at: now)
            }
        }
        return Set(tasks.map(\.id))
    }

    /// The owner lets the CEO allow web reading: one record per goal. What is allowed is the roles' own search and page
    /// reading; a command that wants the network is still held for the owner.
    private func allowWebForCEO(_ goal: GoalRecord, _ tasks: [PlanTask]) throws {
        let now = store.now()
        let store = store
        let decided = try store.write { db -> Bool in
            let mine = Column("goal_id") == goal.id && Column("topic") == DecisionTopic.web.rawValue
            guard try DecisionRecord.filter(mine).isEmpty(db) else { return false }
            var row = DecisionRecord(
                topic: .web, goal: goal.id, task: Card.webKind, question: "May this goal read the web?",
                options: ["Yes, reading only", "No"], choice: "Yes, reading only",
                why: "These tasks need facts from the web: \(tasks.map(\.title).joined(separator: ", "))",
                rule: "You let the CEO allow web reading", at: now)
            var undo = DecisionUndo()
            (undo.asksForWeb, undo.card) = (true, Card.web(tasks))
            row.undoJson = undo.json
            row.affectsJson = DecisionRecord.json(tasks.map(\.id))
            try store.insert(row, db)
            return true
        }
        if decided { try note(goal: goal.id, TaskPipeline.decidedKind, ["topic": .string(DecisionTopic.web.rawValue)]) }
    }

    /// Approving a plan that says it uses the web answers that question too.
    func allowWeb(withPlanOf goal: GoalRecord) throws {
        guard config.asksAboutWeb, let json = goal.planJson,
            let plan = try? Self.decoder.decode(Plan.self, from: Data(json.utf8))
        else { return }
        let card = try store.webCard(goal: goal.id)
        let tasks = Self.webTasks(plan, staff: config.staff)
        guard card == nil || card?.state == "pending", !tasks.isEmpty else { return }
        let now = store.now()
        try store.write { db in
            if card == nil { try Card.web(tasks).insert(db, goal: goal.id, task: Card.webKind, session: "", at: now) }
            try db.execute(
                sql: """
                    UPDATE questions SET state = 'answered', answer = ?, answered_at = ?
                    WHERE goal_id = ? AND task_id = ? AND state = 'pending'
                    """, arguments: [Card.webYes, now, goal.id, Card.webKind])
        }
    }
}

extension HQStore {
    func webCard(goal: String) throws -> QuestionRecord? {
        try read { db in
            try QuestionRecord.filter(Column("goal_id") == goal && Column("task_id") == Card.webKind)
                .order(Column("rowid").desc).fetchOne(db)
        }
    }

    /// What the owner said when they didn't say yes. Anything that isn't a plain yes keeps the goal off the web.
    func webRefusal(goal: String) throws -> String? {
        guard let answer = try webCard(goal: goal)?.answer, !answer.lowercased().hasPrefix("yes") else { return nil }
        return answer
    }
}

extension Card {
    static let webKind = "web"
    static let webYes = "Yes, for this goal"
    static let webAlways = "Yes, for every goal"

    static func web(_ tasks: [PlanTask]) -> Card {
        let list = tasks.map { "- \($0.title) (\($0.role.replacingOccurrences(of: "-", with: " ")))" }
        return Card(
            text: """
                This goal needs facts from the web:
                \(list.joined(separator: "\n"))

                Claude Code searches and reads public pages with your subscription, with no new account or key. \
                Only search words and page addresses leave this Mac. It posts nothing and signs in nowhere.
                """,
            options: [
                .init(label: webYes),
                .init(label: webAlways, detail: "The CEO allows it from now on, for reading only"),
                .init(label: "No", detail: "The CEO plans it without the web"),
            ], recommended: webYes, kind: webKind)
    }

    func optionsJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(bytes: try encoder.encode(options), encoding: .utf8) ?? "[]"
    }
}

extension TaskPipeline {
    /// The plan checker's rules for this goal, with the web taken from every card when the owner said no.
    func context() throws -> PlanContext {
        var context = Orchestrator.planContext(goal, config: config)
        if try store.webRefusal(goal: goal.id) != nil {
            context.rolePermissions = context.rolePermissions.mapValues { $0.subtracting([.web]) }
        }
        return context
    }

    /// A task that never ran, judged by today's plan checker: its plan may be older than the checker, or its role's
    /// card or the owner's answer about the web may have changed since. The CEO changes the plan before the run
    /// that would fail. Once per task: the owner may still want it tried.
    func failsPlanCheck(_ task: PlanTask, _ record: TaskRecord, worktree: URL) async throws -> Step? {
        guard hasCEO, record.attempt == 0, record.sessionId == nil,
            try count("task.cannot", task: task.id) == 0,
            let index = plan.tasks.firstIndex(where: { $0.id == task.id })
        else { return nil }
        let issues = PlanValidator.permissionIssues(plan, context: try context()).filter {
            $0.path.hasPrefix("tasks[\(index)]")
        }
        guard !issues.isEmpty else { return nil }
        var reason = issues.map { "\($0.rule) (\($0.value))" }.joined(separator: "; ")
        if let words = try store.webRefusal(goal: goal.id) {
            reason += ". The owner said about using the web: \(words)"
        }
        return try await blockedByPlan(task, .permissions, reason: reason, suggestion: nil, worktree: worktree)
    }
}

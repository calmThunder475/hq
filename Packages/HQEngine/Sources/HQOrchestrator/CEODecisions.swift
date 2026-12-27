import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// What it takes to put things back as they were before a CEO decision (plan part 14).
struct DecisionUndo: Codable {
    /// The tasks' rows from before.
    var tasks: [TaskRecord] = []
    /// Tasks the decision added.
    var added: [String] = []
    var edges: [TaskEdgeRecord] = []
    var planBefore: String?
    /// The plan the decision made: when it has changed again since, there is nothing safe to go back to.
    var planAfter: String?
    /// The goal waits for the owner's Approve plan again.
    var asksForPlan = false
    /// The goal's card about the web opens again.
    var asksForWeb = false
    /// What the owner decides instead, on the task the decision was about.
    var card: Card?
    var reason = BlockReason.question
    var resumePurpose: String?

    var json: String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)).flatMap { String(bytes: $0, encoding: .utf8) }
    }
}

extension HQStore {
    /// Every CEO decision goes through here. One of the owner's topics is refused, whoever asks.
    public func insert(_ decision: DecisionRecord, _ db: Database) throws {
        guard decision.topic.group != .always else { throw OrchestratorError.ownersCall(decision.topic) }
        var row = decision
        row.question = redactor.redact(row.question)
        row.choice = redactor.redact(row.choice)
        row.why = redactor.redact(row.why)
        row.rule = redactor.redact(row.rule)
        row.optionsJson = DecisionRecord.json(row.options.map(redactor.redact))
        try row.insert(db)
    }
}

extension TaskPipeline {
    static let decidedKind = "ceo.decided"

    /// Records a decision and makes its change to the task, in one write. `card` is what the owner gets when they
    /// overturn it.
    func decide(
        _ task: PlanTask, _ decision: DecisionRecord, card: Card?, reason: BlockReason = .question,
        resumePurpose: RunPurpose? = .work, change: @Sendable (inout TaskRecord) -> Void = { _ in }
    ) throws {
        let card = card.map { screened($0).card.redacted(store.redactor) }
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal.id, "id": task.id]) else { return }
            var row = decision
            row.affectsJson = DecisionRecord.json([task.id])
            if let card {
                var undo = DecisionUndo(tasks: [record])
                (undo.card, undo.reason, undo.resumePurpose) = (card, reason, resumePurpose?.rawValue)
                row.undoJson = undo.json
            }
            try store.insert(row, db)
            change(&record)
            try record.update(db)
        }
        try event(task.id, Self.decidedKind, ["topic": .string(decision.topic.rawValue)])
    }

    /// The task's next run starts: its state changes, and the decisions behind the run have taken effect. False when the
    /// owner overturned one in the meantime, so the task waits for them.
    func begins(_ id: String, _ change: @Sendable (inout TaskRecord) -> Void) throws -> Bool {
        let now = store.now()
        return try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal.id, "id": id]) else { return false }
            if case .blocked? = record.taskState { return false }
            // The plan itself was overturned.
            if try GoalRecord.fetchOne(db, key: goal.id)?.state == .awaitingApproval { return false }
            change(&record)
            try record.update(db)
            try DecisionRecord.begin(db, goal: goal.id, task: id, at: now)
            return true
        }
    }

    // swiftlint:disable:next function_parameter_count
    func decision(
        _ topic: DecisionTopic, _ task: PlanTask, _ question: String, options: [String] = [], choice: String,
        why: String, rule: String
    ) -> DecisionRecord {
        DecisionRecord(
            topic: topic, goal: goal.id, task: task.id, question: question, options: options, choice: choice, why: why,
            rule: rule, at: store.now())
    }
}

extension Orchestrator {
    /// Takes back a decision of the CEO's whose effect hasn't begun: everything is as it was, and the owner gets the
    /// question. Hiring and training have their own undo in the office.
    public func overturn(_ id: Int64) throws {
        let now = store.now()
        let row = try store.write { db -> DecisionRecord in
            guard var row = try DecisionRecord.fetchOne(db, key: id), row.canOverturn, let goalID = row.goalId,
                let undo = row.undoJson.flatMap({ try? JSONDecoder().decode(DecisionUndo.self, from: Data($0.utf8)) })
            else { throw OrchestratorError.tooLate }
            guard var goal = try GoalRecord.fetchOne(db, key: goalID), goal.state == .running else {
                throw OrchestratorError.tooLate
            }
            if let after = undo.planAfter {
                guard goal.planJson == after else { throw OrchestratorError.tooLate }
                goal.planJson = undo.planBefore
                for task in undo.added { try TaskRecord.deleteOne(db, key: ["goal_id": goalID, "id": task]) }
                try TaskEdgeRecord.filter(Column("goal_id") == goalID).deleteAll(db)
                for edge in undo.edges { try edge.insert(db) }
            }
            if undo.asksForPlan { goal.state = .awaitingApproval }
            goal.updatedAt = now
            try goal.update(db)
            for var task in undo.tasks {
                task.updatedAt = now
                if task.id == row.taskId, undo.card != nil {
                    task.resumePurpose = undo.resumePurpose
                    task.set(.blocked(undo.reason), at: now)
                }
                try task.update(db)
            }
            if let card = undo.card, let task = row.taskId {
                let session = undo.tasks.first { $0.id == task }?.sessionId ?? ""
                try card.insert(
                    db, goal: goalID, task: undo.asksForWeb ? Card.webKind : task, session: session, at: now)
            }
            row.overturnedAt = now
            try row.update(db)
            return row
        }
        try note(goal: row.goalId, task: row.taskId, "ceo.overturned", ["topic": .string(row.topic.rawValue)])
    }

    /// The CEO started this goal's plan by itself: one record, which the owner can take back until a task runs.
    static func planDecision(_ goal: GoalRecord, _ plan: Plan, estimate: Int, topic: DecisionTopic, at now: Date)
        -> DecisionRecord
    {
        var undo = DecisionUndo()
        undo.asksForPlan = true
        let roles = Set(plan.tasks.map(\.role)).count
        var row = DecisionRecord(
            topic: topic, goal: goal.id, task: nil, question: "Start the plan for \u{201C}\(goal.title)\u{201D}?",
            options: ["Start it", "Ask you first"], choice: "Started it",
            why: "\(plan.tasks.count) tasks for \(roles) \(roles == 1 ? "role" : "roles"), about "
                + "\(GoalEstimate.words(estimate)) tokens by earlier tasks.",
            rule: topic == .bigGoal
                ? "You let the CEO start costly goals"
                : "It is under your usage limit for a goal and in HQ's own folder",
            at: now)
        row.affectsJson = DecisionRecord.json(plan.tasks.map(\.id))
        row.undoJson = undo.json
        return row
    }
}

/// What a plan is likely to use, from what earlier tasks took (decision 303).
enum GoalEstimate {
    /// A task of a role that never finished one.
    static let firstGuess = 60_000

    static func tokens(_ plan: Plan, _ store: HQStore) throws -> Int {
        let known = try store.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT role, AVG(total) AS average FROM (
                      SELECT t.role AS role, SUM(u.input_tokens + u.output_tokens + u.cache_write_tokens) AS total
                      FROM usage u JOIN sessions s ON s.id = u.session_id
                      JOIN tasks t ON t.goal_id = s.goal_id AND t.id = s.task_id
                      WHERE t.state = 'done' GROUP BY t.goal_id, t.id)
                    GROUP BY role
                    """
            ).reduce(into: [String: Int]()) { $0[$1["role"]] = Int(($1["average"] as Double?) ?? 0) }
        }
        return plan.tasks.reduce(0) { $0 + (known[$1.role] ?? firstGuess) }
    }

    static func words(_ tokens: Int) -> String {
        tokens.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US")))
    }
}

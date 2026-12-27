import Foundation
import GRDB
import HQModel
import HQStore

/// The owner's budget for one goal (gate 1, Q9): off unless they set it, and only they change it.
extension Orchestrator {
    /// Sets, changes or takes away a goal's budget, also while it is worked on. A goal that had used up the old one goes
    /// on when there is room in the new one, and the tasks it stopped resume their sessions.
    public func setBudget(_ id: String, _ budget: GoalBudget) throws {
        let goal = try load(id)
        let used = try store.use(goal: id)
        let resumes = goal.state == .budgetPaused && !budget.isExceeded(by: used)
        try setGoal(id) {
            $0.budget = budget
            if resumes { $0.state = .running }
        }
        gate.meter(id)?.set(budget)
        if resumes {
            let now = store.now()
            let note =
                budget.isSet
                ? "The owner raised this goal's budget to \(budget.words). Continue."
                : "The owner took this goal's budget away. Continue."
            try store.write { db in
                for var task in try TaskRecord.filter(Column("goal_id") == id).fetchAll(db)
                where task.taskState == .blocked(.budget) {
                    task.resumeNote = note
                    task.set(.working, at: now)
                    try task.update(db)
                }
            }
        }
        try record(
            OwnerDecision(action: .raiseBudget, toolCalls: budget.toolCalls, tokens: budget.tokens), goal: id)
    }

    /// The most tokens one decision meeting may use (Settings → Usage).
    public static let meetingBudgetKey = "meetings.tokens"

    /// The owner stops a goal whose budget is used up: nothing starts again, and its files stay until they discard it.
    public func stopGoal(_ id: String) throws {
        guard try load(id).state == .budgetPaused else { return }
        try setGoal(id) { $0.state = .failed }
        try pauseUnfinished(id)
        try closeCards(id)
        try note(goal: id, "goal.stopped", [:])
        try record(OwnerDecision(action: .stopGoal), goal: id)
    }
}

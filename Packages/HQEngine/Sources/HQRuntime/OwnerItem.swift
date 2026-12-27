import Foundation
import GRDB
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// One thing that waits for the owner.
public struct OwnerItem: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case heldCall, question, plan, budget, report, training
    }
    /// The card's own id: an approval's, a question's, or the goal's for a plan or a Report.
    public var id: String
    public var kind: Kind
    public var goal: String
    public var task: String?
    /// Who brings it, as a role slug.
    public var role: String
    public var title: String

    public init(id: String, kind: Kind, goal: String, task: String? = nil, role: String, title: String) {
        self.id = id
        self.kind = kind
        self.goal = goal
        self.task = task
        self.role = role
        self.title = title
    }

    /// Held calls, questions and decision cards, plans to approve, budgets that ran out and Reports to merge, in the Inbox's order. The demo's
    /// Report isn't one: there is nothing to merge.
    static func all(_ db: Database) throws -> [OwnerItem] {
        var roles: [String: String] = [:]
        for task in try TaskRecord.fetchAll(db) { roles["\(task.goalId)/\(task.id)"] = task.role }
        func role(_ goal: String, _ task: String) -> String {
            goal == CapAdvice.goal ? "chief-of-staff" : roles["\(goal)/\(task)"] ?? "ceo"
        }

        let calls = try ApprovalRecord.filter(Column("state") == ApprovalRecord.State.pending.rawValue)
            .order(Column("created_at")).fetchAll(db)
            .map {
                OwnerItem(
                    id: $0.id, kind: .heldCall, goal: $0.goalId, task: $0.taskId, role: role($0.goalId, $0.taskId),
                    title: $0.summary)
            }
        let questions = try QuestionRecord.filter(Column("state") == "pending").order(Column("created_at")).fetchAll(db)
            .map {
                OwnerItem(
                    id: $0.id, kind: .question, goal: $0.goalId, task: $0.taskId, role: role($0.goalId, $0.taskId),
                    title: $0.question)
            }
        let goals = try GoalRecord.filter(Column("id") != DemoGoal.id).order(Column("created_at").desc).fetchAll(db)
        let plans = goals.filter { $0.state == .awaitingApproval }
            .map { OwnerItem(id: $0.id, kind: .plan, goal: $0.id, role: "ceo", title: $0.title) }
        let budgets = goals.filter { $0.state == .budgetPaused }
            .map { OwnerItem(id: $0.id, kind: .budget, goal: $0.id, role: "ceo", title: $0.title) }
        let reports = goals.filter { $0.state == .readyToMerge }
            .map { OwnerItem(id: $0.id, kind: .report, goal: $0.id, role: "ceo", title: $0.title) }
        let training =
            try TrainingBook.waitingReport(db)
            ? [
                OwnerItem(
                    id: TrainingBook.goal, kind: .training, goal: TrainingBook.goal, role: "hr-recruiter",
                    title: "Training report")
            ] : []
        return calls + questions + plans + budgets + reports + training
    }
}

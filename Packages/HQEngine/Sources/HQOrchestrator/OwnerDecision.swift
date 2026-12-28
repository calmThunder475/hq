import Foundation
import HQModel
import HQStore

/// One owner action on a goal, kept for goal replay (CEO E1, the `owner_decisions` track). `seq` is how many
/// times the goal had advanced before the owner acted; replay applies the decision at the same point.
public struct OwnerDecision: Sendable, Equatable, Codable {
    public enum Action: String, Sendable, Codable {
        case approvePlan = "approve_plan"
        case answerApproval = "answer_approval"
        case answerQuestion = "answer_question"
        case raiseBudget = "raise_budget"
        case stopGoal = "stop_goal"
        case pause, unpause, retry, merge, discard
    }

    public var seq: Int
    public var action: Action
    /// The approval or question it answers.
    public var id: String?
    public var task: String?
    public var allow: Bool?
    /// The owner's answer, or the note on a denial (redacted like every event).
    public var text: String?
    public var toolCalls: Int?
    public var tokens: Int?

    public init(
        seq: Int = 0, action: Action, id: String? = nil, task: String? = nil, allow: Bool? = nil, text: String? = nil,
        toolCalls: Int? = nil, tokens: Int? = nil
    ) {
        self.seq = seq
        self.action = action
        self.id = id
        self.task = task
        self.allow = allow
        self.text = text
        self.toolCalls = toolCalls
        self.tokens = tokens
    }

    enum CodingKeys: String, CodingKey {
        case seq, action, id, task, allow, text, tokens
        case toolCalls = "tool_calls"
    }

    static let kind = "owner.decision"
    static let advancedKind = "goal.advanced"
}

extension Orchestrator {
    func record(_ decision: OwnerDecision, goal: String) throws {
        let payload = String(bytes: try JSONEncoder().encode(decision), encoding: .utf8) ?? "{}"
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: OwnerDecision.kind, payload: payload, goalId: goal, taskId: decision.task)
        )
    }

    func recordAdvanced(_ goal: String, _ progress: GoalProgress) throws {
        try note(goal: goal, OwnerDecision.advancedKind, ["progress": .string(progress.label)])
    }
}

extension GoalProgress {
    /// A short name for logs and replay checks.
    public var label: String {
        switch self {
        case .problem: "problem"
        case .awaitingPlanApproval: "awaiting_plan_approval"
        case .waiting: "waiting"
        case .waitingForGoal: "waiting_for_goal"
        case .budgetPaused: "budget_paused"
        case .failed: "failed"
        case .readyToMerge: "ready_to_merge"
        case .onboarded: "onboarded"
        case .databasePaused: "database_paused"
        case .startsPaused: "starts_paused"
        }
    }
}

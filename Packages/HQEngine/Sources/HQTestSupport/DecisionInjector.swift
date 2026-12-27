import Foundation
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator

/// Replays an exported goal (CEO E1). Test and preview builds only: the release app takes the owner's answers
/// from its UI alone, and a test checks it never links this module.
///
/// It creates the goal, advances it as many times as the original did, and applies each owner decision at its
/// sequence point through the same orchestrator entry points the UI calls.
public enum DecisionInjector {
    public enum ReplayError: Error, Equatable, CustomStringConvertible {
        case incomplete(OwnerDecision.Action, String)
        case unsupportedFormat(String)

        public var description: String {
            switch self {
            case .incomplete(let action, let field): "HQ-REPLAY-001: a \(action.rawValue) decision has no \(field)"
            case .unsupportedFormat(let format): "HQ-REPLAY-002: can't replay format \(format)"
            }
        }
    }

    /// The FakeAdapter that plays the export's `adapter_events`.
    public static func adapter(
        for replay: GoalReplay, clock: any EngineClock, redactor: Redactor = Redactor(), git: Git? = nil
    ) -> FakeAdapter {
        FakeAdapter(scenario: replay.adapterEvents, clock: clock, redactor: redactor, git: git)
    }

    /// Plays the goal on `orchestrator` (which must run on `adapter(for:)`) and returns its last progress.
    @discardableResult
    public static func replay(_ replay: GoalReplay, on orchestrator: Orchestrator) async throws -> GoalProgress? {
        guard replay.format == GoalReplay.currentFormat else { throw ReplayError.unsupportedFormat(replay.format) }
        let goal = replay.goal
        if goal.id != DemoGoal.id {
            try await orchestrator.createGoal(
                id: goal.id, title: goal.title, prompt: goal.prompt, kind: .none,
                budget: GoalBudget(toolCalls: goal.budgetToolCalls))
        }
        var progress: GoalProgress?
        for point in 0..<replay.advances {
            try await apply(replay.ownerDecisions.filter { $0.seq == point }, goal: goal.id, on: orchestrator)
            progress =
                if goal.id == DemoGoal.id, point == 0 {
                    try await orchestrator.startDemo()
                } else {
                    try await orchestrator.advance(goal.id)
                }
        }
        try await apply(replay.ownerDecisions.filter { $0.seq >= replay.advances }, goal: goal.id, on: orchestrator)
        return progress
    }

    static func apply(_ decisions: [OwnerDecision], goal: String, on orchestrator: Orchestrator) async throws {
        for decision in decisions { try await apply(decision, goal: goal, on: orchestrator) }
    }

    static func apply(_ decision: OwnerDecision, goal: String, on orchestrator: Orchestrator) async throws {
        func need<Value>(_ value: Value?, _ field: String) throws -> Value {
            guard let value else { throw ReplayError.incomplete(decision.action, field) }
            return value
        }
        switch decision.action {
        case .approvePlan: try await orchestrator.approvePlan(goal)
        case .answerApproval:
            try await orchestrator.answerApproval(
                try need(decision.id, "id"), allow: decision.allow ?? false, note: decision.text)
        case .answerQuestion:
            try await orchestrator.answerQuestion(try need(decision.id, "id"), answer: decision.text ?? "")
        case .raiseBudget:
            try await orchestrator.setBudget(goal, GoalBudget(toolCalls: decision.toolCalls, tokens: decision.tokens))
        case .stopGoal: try await orchestrator.stopGoal(goal)
        case .pause: try await orchestrator.pause(goal: goal, task: try need(decision.task, "task"))
        case .unpause: try await orchestrator.unpause(goal: goal, task: try need(decision.task, "task"))
        case .retry: try await orchestrator.retry(goal: goal, task: try need(decision.task, "task"))
        case .merge: try await orchestrator.merge(goal: goal)
        case .discard: try await orchestrator.discard(goal: goal)
        }
    }
}

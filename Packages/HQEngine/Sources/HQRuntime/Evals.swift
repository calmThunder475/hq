import Foundation
import HQModel
import HQOrchestrator
import HQStore

/// One eval goal: `Evals/goals/<id>.json`. Every eval goal starts from nothing (`kind: none`), in HQ's scratch.
public struct EvalGoal: Sendable, Codable, Equatable {
    public enum Kind: String, Sendable, Codable, CaseIterable { case code, research, writing, mixed }

    public var id: String
    public var kind: Kind
    /// The size the goal should get; a plan of another size is scored, not failed.
    public var size: GoalSize
    public var title: String
    public var prompt: String
    /// In the 5-goal smoke subset.
    public var smoke: Bool
    /// Paths the goal branch or the docs folder should end up with.
    public var expect: [String]

    public static func load(_ folder: URL) throws -> [EvalGoal] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
        return try files.map { try JSONDecoder().decode(EvalGoal.self, from: Data(contentsOf: $0)) }
    }

    /// Runs a goal of this size is expected to take (plan, work, reviews, QA, the CEO's own), for the quota note.
    public var expectedRuns: Int {
        switch size {
        case .small: 6
        case .medium: 14
        case .large: 24
        }
    }
}

/// How one eval goal did.
public struct EvalScore: Sendable, Codable, Equatable {
    public var goal: String
    /// A plan passed validation.
    public var planValid: Bool
    /// The plan's size matched the goal's.
    public var sizeMatched: Bool
    /// It reached a Report.
    public var reported: Bool
    /// Tasks done out of planned.
    public var tasksDone: Int
    public var tasksPlanned: Int
    /// `done_when` commands HQ couldn't run (left to the owner).
    public var unchecked: Int
    public var reviewRounds: Int
    /// Expected paths found in the branch's files or the docs folder.
    public var expectedFound: Int
    public var expectedTotal: Int
    /// Questions or approvals that would have stopped for the owner.
    public var ownerStops: Int
    public var toolCalls: Int
    public var tokens: Int
    /// Usage weighted by model size (`UsageSplit.weighted`); 0 when the runs weren't routed.
    public var units: Double = 0
    public var outcome: String

    /// Passes when it reached a Report with every task done and every expected path, and never needed the owner.
    public var passed: Bool {
        reported && tasksDone == tasksPlanned && expectedFound == expectedTotal && ownerStops == 0
    }
}

public enum EvalScorer {
    public static func score(_ goal: EvalGoal, progress: GoalProgress, store: HQStore, goalID: String) throws
        -> EvalScore
    {
        let tasks = try store.tasks(goal: goalID)
        let record = try store.read { db in try GoalRecord.fetchOne(db, key: goalID) }
        let events = try store.events(goal: goalID)
        let usage = try store.usageTotals(goal: goalID)
        let stops = try store.read { db in
            try QuestionRecord.filter(sql: "goal_id = ?", arguments: [goalID]).fetchCount(db)
                + ApprovalRecord.filter(sql: "goal_id = ?", arguments: [goalID]).fetchCount(db)
        }
        var found = 0
        var outcome = "\(progress)"
        if case .readyToMerge(let report) = progress {
            let paths = Set(report.files.map(\.path)).union(report.documents.map { "docs/\($0)" })
            found =
                goal.expect.filter { wanted in paths.contains { $0 == wanted || $0.hasSuffix("/" + wanted) } }
                .count
            outcome = "report"
        }
        return EvalScore(
            goal: goal.id, planValid: record?.planJson != nil, sizeMatched: record?.size == goal.size,
            reported: outcome == "report", tasksDone: tasks.filter { $0.taskState == .done }.count,
            tasksPlanned: tasks.count, unchecked: events.filter { $0.kind == "check.unchecked" }.count,
            reviewRounds: tasks.map(\.reviewRound).reduce(0, +), expectedFound: found,
            expectedTotal: goal.expect.count, ownerStops: stops, toolCalls: usage.toolCalls, tokens: usage.tokens,
            units: try store.usageSplit(goal: goalID)?.weighted ?? 0, outcome: outcome)
    }

    /// The results table, one row per goal, and the totals.
    public static func summary(_ scores: [EvalScore], date: String) -> String {
        var lines = [
            "# Eval results, \(date)", "",
            "| Goal | Passed | Plan | Size | Tasks | Expected | Rounds | Owner stops | Tool calls | Tokens |",
            "|---|---|---|---|---|---|---|---|---|---|",
        ]
        for score in scores {
            lines.append(
                "| \(score.goal) | \(score.passed ? "yes" : "no") | \(score.planValid ? "valid" : "invalid") | "
                    + "\(score.sizeMatched ? "as expected" : "different") | \(score.tasksDone)/\(score.tasksPlanned) | "
                    + "\(score.expectedFound)/\(score.expectedTotal) | \(score.reviewRounds) | \(score.ownerStops) | "
                    + "\(score.toolCalls) | \(score.tokens) |")
        }
        let passed = scores.filter(\.passed).count
        lines += [
            "",
            "\(passed) of \(scores.count) passed; \(scores.map(\.tokens).reduce(0, +)) tokens, "
                + "\(scores.map(\.toolCalls).reduce(0, +)) tool calls.",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    /// What the owner is told before any quota is used.
    public static func quotaNote(_ goals: [EvalGoal]) -> String {
        let runs = goals.map(\.expectedRuns).reduce(0, +)
        return "This runs \(goals.count) goals on your Claude subscription: about \(runs) agent runs. It uses "
            + "your plan's quota (no money, no API key), and every goal works only in HQ's scratch folders."
    }
}

/// Runs eval goals one at a time through an orchestrator and scores each.
public struct EvalRunner: Sendable {
    public let orchestrator: Orchestrator
    public let store: HQStore

    public init(orchestrator: Orchestrator, store: HQStore) {
        self.orchestrator = orchestrator
        self.store = store
    }

    public func run(_ goals: [EvalGoal], prefix: String) async throws -> [EvalScore] {
        var scores: [EvalScore] = []
        for goal in goals {
            let id = String("\(prefix)-\(goal.id)".prefix(48)).lowercased()
            try await orchestrator.createGoal(
                id: id, title: goal.title, prompt: goal.prompt, kind: .none)
            let progress = try await orchestrator.advance(id)
            scores.append(try EvalScorer.score(goal, progress: progress, store: store, goalID: id))
        }
        return scores
    }
}

import Foundation
import GRDB
import HQGit
import HQModel
import HQStore

/// Merge and Discard, the owner's two answers to a Report (M4's trial list).
extension Orchestrator {
    /// Merges a goal with no workspace: `main` in its HQ work repo fast-forwards to the goal branch, and the goal
    /// is retired (history bundled, worktrees to the Trash). Goals in the owner's projects go through `merge(goal:way:)`.
    public func merge(goal id: String) throws {
        let goal = try load(id)
        guard goal.state == .readyToMerge else { throw OrchestratorError.notMergeable(id) }
        guard goal.workspaceKind == .none else { throw OrchestratorError.ownerMergeLater(id) }
        let repo = try goalRepo(goal)
        try git.completeWorkGoal(repo)
        try retire(repo, goal: id)
        try setGoal(id) { $0.state = .merged }
        try note(goal: id, "goal.merged", [:])
        try record(OwnerDecision(action: .merge, id: id, task: nil), goal: id)
    }

    /// Discards a goal wherever it stands: its runs are stopped, its open cards closed, its history bundled, and its
    /// worktrees go to the Trash, so nothing is deleted outright and nothing reaches any branch of the owner's.
    public func discard(goal id: String) async throws {
        let before = try load(id).state
        guard before != .merged, before != .discarded else { throw OrchestratorError.notMergeable(id) }
        try setGoal(id) { $0.state = .discarded }
        do {
            let sleeping = try store.tasks(goal: id).contains { $0.taskState == .asleep }
            try pauseUnfinished(id)
            await slots.withdraw(goal: id)
            // A task asleep until a usage reset holds no files and finds itself paused when it wakes.
            var waits = sleeping ? 100 : 750
            while advancing.contains(id), waits > 0 {
                live.stop(goal: id)
                waits -= 1
                try await SystemClock().sleep(for: .milliseconds(20))
            }
            let goal = try load(id)
            if goal.repoJson != nil { try retire(try goalRepo(goal), goal: id) }
        } catch {
            try setGoal(id) { $0.state = before }
            throw error
        }
        try closeCards(id)
        try note(goal: id, "goal.discarded", [:])
        try record(OwnerDecision(action: .discard, id: id, task: nil), goal: id)
    }

    func pauseUnfinished(_ goal: String) throws {
        let now = store.now()
        try store.write { db in
            for var task in try TaskRecord.filter(Column("goal_id") == goal).fetchAll(db)
            where !(task.taskState?.isFinished ?? true) {
                task.set(.paused, at: now)
                try task.update(db)
            }
        }
    }

    /// A discarded goal asks for nothing more.
    func closeCards(_ goal: String) throws {
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: "UPDATE approvals SET state = 'expired', answered_at = ? WHERE goal_id = ? AND state = 'pending'",
                arguments: [now, goal])
            try db.execute(
                sql: "UPDATE questions SET state = 'closed', answered_at = ? WHERE goal_id = ? AND state = 'pending'",
                arguments: [now, goal])
        }
    }

    func retire(_ repo: GoalRepo, goal: String) throws {
        try git.retire(repo) { action in
            try? note(goal: goal, "goal.retire", ["step": .string("\(action)")])
        }
    }
}

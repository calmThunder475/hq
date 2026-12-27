import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator
import HQStore

/// A finished piece of work, step by step, with the files as they were (owner changes b, item 5).
public struct Replay: Sendable, Equatable {
    public var title: String
    public var steps: [LogLine]
    /// The task's commits, oldest first.
    public var commits: [TaskCommit]

    /// How many of the commits had been made at a step. A commit follows the run that made it.
    public func commitCount(at step: Int) -> Int {
        guard steps.indices.contains(step) else { return commits.count }
        guard step < steps.count - 1 else { return commits.count }
        return commits.filter { $0.date <= steps[step].time }.count
    }
}

extension Office {
    static let mostReplaySteps = 2000

    public func replay(_ entry: HistoryEntry, by employee: String) async throws -> Replay {
        let purposes = Set(RunPurpose.allCases.map(\.rawValue)).filter { Self.historyKind($0) == entry.kind }
        let sessions = try store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == entry.goal && Column("task_id") == entry.task && Column("employee_id") == employee
                    && purposes.contains(Column("purpose"))
            ).order(Column("rowid")).fetchAll(db)
        }
        let worktree = try store.tasks(goal: entry.goal).first { $0.id == entry.task }?.worktree
        let redactor = store.redactor, git = git, repo = try goalRepo(entry.goal)
        // Whole logs and git: never on the office's own queue.
        return try await Task.detached {
            var steps = sessions.compactMap(\.logPath).flatMap {
                Self.log(
                    at: URL(filePath: $0), redactor: redactor, within: worktree.map { URL(filePath: $0) },
                    count: Self.mostReplaySteps)
            }
            steps = Array(steps.suffix(Self.mostReplaySteps))
            for index in steps.indices { steps[index].id = index }
            return Replay(
                title: entry.title, steps: steps, commits: try repo.map { try git.commits($0, task: entry.task) } ?? [])
        }.value
    }

    /// What one commit did to one file.
    nonisolated public func diff(goal: String, commit: String, file: String) async throws -> [DiffLine] {
        guard let repo = try goalRepo(goal) else { return [] }
        return try git.diff(repo, commit: commit, file: file).map { line in
            var line = line
            line.text = store.redactor.redact(line.text)
            return line
        }
    }

    nonisolated func goalRepo(_ goal: String) throws -> GoalRepo? {
        try store.goal(goal)?.repoJson.flatMap { try? JSONDecoder().decode(GoalRepo.self, from: Data($0.utf8)) }
    }
}

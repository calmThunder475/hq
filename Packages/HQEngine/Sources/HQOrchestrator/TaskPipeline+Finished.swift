import Foundation
import HQAdapters
import HQGit
import HQModel

/// What comes after a run that finished.
extension TaskPipeline {
    enum Step { case next(RunPurpose), resumeWork, stop }

    func afterFinished(_ task: PlanTask, _ purpose: RunPurpose, text: String, worktree: URL) async throws -> Step {
        try recordLessons(task, purpose, text: text)
        if purpose == .work || task.phase != .build { try keepNotes(task, text: text) }
        switch purpose {
        case .work:
            if let step = try await beyondMe(task, text: text, worktree: worktree) { return step }
            if let step = try await keepsBrief(task, text: text) { return step }
            if let step = try await asks(task, text: text, worktree: worktree) { return step }
            try await commitWork(task, worktree: worktree)
            if let step = try await emptyHanded(task, text: text, worktree: worktree) { return step }
            if let step = try await keepsRules(task, worktree: worktree) { return step }
            if task.phase == .build {
                let undeclared = HQGit.undeclared(
                    try await lane.run { try git.changedFiles(repo, task: task.id) }, touches: task.touches)
                try update(task.id) { $0.detail = undeclared.isEmpty ? nil : undeclared.joined(separator: "\n") }
                return .next(.review)
            }
            try await complete(task)
            return .stop
        case .review, .qa:
            return try await afterVerdict(task, purpose, text: text, worktree: worktree)
        default:
            return .stop
        }
    }
}

import Foundation
import HQGit
import HQModel

/// HQ's own commit of a task's work (trial-run finding 4): employees never need git write access.
extension TaskPipeline {
    static let noCommit = """
        No commit on the task branch: nothing in the worktree changed. Make the change the task asks for in the \
        worktree's files; HQ commits it for you when you hand back.
        """

    func commitWork(_ task: PlanTask, worktree: URL) async throws {
        let role = Self.role(task, .work)
        let message = "\(task.id): \(task.title)\n\nWork by the \(role) in HQ, committed by HQ."
        let commit = try await lane.run {
            try git.commitTask(worktree, message: message, author: HQGit.author(role: role))
        }
        if let commit { try event(task.id, "task.committed", ["commit": .string(commit)]) }
        guard try await lane.run({ try git.isClean(worktree) }) else {
            throw OrchestratorError.uncommitted(task.id)
        }
    }
}

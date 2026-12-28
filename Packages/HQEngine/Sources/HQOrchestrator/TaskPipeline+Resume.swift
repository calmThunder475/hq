import Foundation
import HQAdapters
import HQGit
import HQModel
import HQStore

extension TaskPipeline {
    /// The first purpose a task runs: review and test tasks are a reviewer's or QA's run of the goal branch.
    static func firstPurpose(_ task: PlanTask) -> RunPurpose {
        switch task.phase {
        case .review: .review
        case .test: .qa
        default: .work
        }
    }

    /// Who does this run. A build task that isn't technical is reviewed inside its own department.
    func role(_ task: PlanTask, _ purpose: RunPurpose) -> String {
        purpose == .review && task.phase != .review
            ? config.staff.reviewer(of: task.role) : Self.role(task, purpose)
    }

    static func role(_ task: PlanTask, _ purpose: RunPurpose) -> String {
        switch purpose {
        // A goal's own review or test task is done by whoever the CEO gave it to; build tasks always get these two.
        case .review where task.phase != .review: "tech-lead"
        case .qa where task.phase != .test: "qa-engineer"
        default: task.role
        }
    }

    /// The resume contract: a task with a stored session and a resume note continues that session, and the note
    /// always carries `git status` and a diff summary of the worktree.
    func resumeFor(_ record: TaskRecord, worktree: URL) async throws -> Resume? {
        guard record.resumePurpose != nil || record.resumeNote != nil, let session = record.sessionId else {
            return nil
        }
        let note = record.resumeNote ?? "Continue where you left off."
        return Resume(sessionID: session, note: note + "\n\n" + (try await gitContext(worktree)))
    }

    func gitContext(_ worktree: URL) async throws -> String {
        let git = git.git
        let goalBranch = repo.goalBranch
        return try await lane.run {
            let status = try git.run(["status", "--short"], in: worktree).output
            let diff = try git.run(["diff", "--stat", "\(goalBranch)...HEAD"], in: worktree).output
            return "git status:\n\(status.isEmpty ? "(clean)" : status)\nChanges on this branch:\n"
                + (diff.isEmpty ? "(none yet)" : diff)
        }
    }

    // MARK: Helpers

    func prompt(_ task: PlanTask, _ purpose: RunPurpose, notes: String?) -> String {
        let main =
            switch purpose {
            case .review: Prompts.review(task, goal: goal.prompt, notes: try? load(task.id).detail)
            case .qa: Prompts.qa(task, goal: goal.prompt)
            default: Prompts.work(task, goal: goal.prompt, notes: notes, routed: config.router != nil)
            }
        return [main + ((try? projectWords(task)) ?? ""), handover(task, purpose)].filter { !$0.isEmpty }.joined(
            separator: "\n\n")
    }

    func ensureWorktree(_ record: inout TaskRecord) async throws -> URL {
        if let path = record.worktree {
            let worktree = URL(filePath: path)
            let id = record.id
            // Made on an earlier attempt: bring in what finished since, when nothing is left uncommitted.
            let outcome = try await lane.run { () -> MergeOutcome? in
                guard try git.isClean(worktree) else { return nil }
                return try git.catchUp(repo, task: id, worktree: worktree)
            }
            if case .conflicts(let files) = outcome {
                try event(id, "task.catch_up_conflict", ["files": .string(files.joined(separator: ", "))])
            }
            return worktree
        }
        let id = record.id
        let url = try await lane.run { try git.addWorktree(repo, task: id) }
        try update(record.id) {
            $0.worktree = url.path
            $0.branch = repo.taskBranch($0.id)
        }
        record = try load(record.id)
        return url
    }

    /// Attempts count from 1 per (task, purpose); a resume keeps the attempt of the session it continues.
    func attemptNumber(_ id: String, _ purpose: RunPurpose, resuming: Bool) throws -> Int {
        let last = try store.read { db in
            try Int.fetchOne(
                db, sql: "SELECT MAX(attempt) FROM sessions WHERE goal_id = ? AND task_id = ? AND purpose = ?",
                arguments: [goal.id, id, purpose.rawValue])
        }
        return resuming ? max(last ?? 1, 1) : (last ?? 0) + 1
    }
}

/// Serialises a goal's git commands without blocking threads: callers suspend until the lane is free.
actor GitLane {
    func run<T: Sendable>(_ body: @Sendable () throws -> T) throws -> T { try body() }
}

extension TaskPipeline {
    /// Another employee found the usage limit: sleep until the shared reset rather than hit it again.
    func sleepThroughSharedLimit(_ id: String) async throws {
        guard let wake = limits.wake(after: store.now()) else { return }
        try update(id) {
            $0.wakeAt = wake
            $0.set(.asleep, at: store.now())
        }
        try event(id, "task.asleep", ["until": .number(wake.timeIntervalSince1970), "shared": .bool(true)])
        try await clock.sleep(until: wake)
    }

    /// A limit sleep may have outlasted a Pause or an Emergency stop: a paused task never starts a run. It keeps
    /// the purpose it will resume with.
    func keptPaused(_ id: String, _ purpose: RunPurpose) throws -> Bool {
        guard try load(id).taskState == .paused else { return false }
        try update(id) { $0.resumePurpose = purpose.rawValue }
        return true
    }
}

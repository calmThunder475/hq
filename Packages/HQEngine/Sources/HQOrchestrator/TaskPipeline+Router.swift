import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

/// The router's part in a running task: naming the work, stepping up a size when a task struggles, and sending
/// work back into the session that did it.
extension TaskPipeline {
    static let qaFailuresBeforeStepUp = 2
    static let emptyHandsBeforeStepUp = 2

    func work(_ task: PlanTask, _ purpose: RunPurpose, worktree: URL) async throws -> Work? {
        guard config.router != nil else { return nil }
        // Getting to know a project runs on Medium at most.
        if goal.purpose == .onboarding { return Work(kind: .research, size: .small) }
        var diff: (files: Int, lines: Int)?
        if purpose == .review { diff = try await diffSize(task, worktree: worktree) }
        return WorkClassifier.work(
            task, purpose: purpose, goalSize: plan.size, realProject: goal.workspaceKind != .none, diff: diff)
    }

    /// What a review reads: the task branch against the goal branch, or the whole goal for a goal-level review.
    private func diffSize(_ task: PlanTask, worktree: URL) async throws -> (files: Int, lines: Int) {
        let git = git
        let repo = repo
        guard task.phase == .build else {
            let stats = try await lane.run { try git.diffStats(repo) }
            return (stats.count, stats.reduce(0) { $0 + ($1.added ?? 0) + ($1.removed ?? 0) })
        }
        let text = try await lane.run {
            try git.git.run(["diff", "--numstat", "\(repo.goalBranch)...HEAD"], in: worktree).output
        }
        let rows = text.split(separator: "\n").map { $0.split(separator: "\t") }
        return (rows.count, rows.reduce(0) { $0 + $1.prefix(2).compactMap { Int($0) }.reduce(0, +) })
    }

    /// Moves the task's own work one size up from the model that just did it. False when it's already on Large
    /// or the owner pinned it.
    func stepUp(_ task: PlanTask, why: String) throws -> Bool {
        guard goal.purpose != .onboarding, let (last, above) = try sizeAbove(task),
            try store.decisionRights().ceoDecides(.modelSize)
        else {
            return false
        }
        // A size up changes nothing that can't be seen on the task's card, so there is nothing to put back.
        try decide(
            task,
            decision(
                .modelSize, task, "Which model should \"\(task.title)\" go on with?",
                options: [last.tier.name, above.name], choice: above.name, why: why,
                rule: "A task that struggles moves one size up"), card: nil)
        try event(
            task.id, ModelRouter.stepUpKind,
            ["from": .string(last.tier.rawValue), "to": .string(above.rawValue), "why": .string(why)])
        return true
    }

    /// The task's last route and the size above it; nil on the biggest one, or when the owner pinned its model.
    func sizeAbove(_ task: PlanTask) throws -> (ModelRoute, ModelTier)? {
        guard config.router != nil, let last = try lastWork(task.id)?.route, !last.pinned, let above = last.tier.above
        else { return nil }
        return (last, above)
    }

    func lastWork(_ task: String) throws -> SessionRecord? {
        try store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task && Column("purpose") == "work"
                    && Column("cli_session_id") != nil
            ).order(Column("rowid").desc).fetchOne(db)
        }
    }

    /// QA failures since the task last moved up.
    func recentQAFailures(_ task: String) throws -> Int {
        let events = try store.read { db in
            try EventRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task
                    && ["verdict", ModelRouter.stepUpKind].contains(Column("kind"))
            ).order(Column("seq")).fetchAll(db)
        }
        return events.reduce(0) { count, event in
            if event.kind == ModelRouter.stepUpKind { return 0 }
            let fields = (try? JSONDecoder().decode([String: JSONValue].self, from: Data(event.payload.utf8))) ?? [:]
            return fields["purpose"] == .string("qa") && fields["pass"] == .bool(false) ? count + 1 : count
        }
    }

    /// Continues the employee's own session with this note, instead of starting over.
    func continueWork(_ task: PlanTask, note: String) throws -> Step {
        guard let session = try lastWork(task.id)?.cliSessionId else { return .next(.work) }
        try update(task.id) {
            $0.sessionId = session
            $0.resumePurpose = RunPurpose.work.rawValue
            $0.resumeNote = note
        }
        return .resumeWork
    }

    /// One more round for the build task's owner with these notes, or the CEO's re-plan when rounds run out.
    func sendBack(_ task: PlanTask, notes: String, worktree: URL) async throws -> Step {
        let round = try load(task.id).reviewRound + 1
        try update(task.id) {
            $0.reviewRound = round
            $0.notes = notes
        }
        guard round < config.maxReviewRounds else {
            return try await replanned(
                task, why: "\(round) review rounds failed:\n\(notes)", resumePurpose: nil, worktree: worktree)
        }
        return config.router == nil ? .next(.work) : try routedSendBack(task, notes: notes)
    }

    /// The step after a failed round, with the router on: a size up when it's time, and the same session.
    func routedSendBack(_ task: PlanTask, notes: String) throws -> Step {
        var why: String?
        if notes.hasPrefix(Self.noCommit) || notes.hasPrefix(Self.notSaved) {
            // One more try on the same model first, and one step up at most (trial finding 23).
            let tries = try count(Self.emptyKind, task: task.id)
            why = tries == Self.emptyHandsBeforeStepUp ? "it handed back nothing twice" : nil
        } else if try recentQAFailures(task.id) >= Self.qaFailuresBeforeStepUp {
            why = "it failed QA twice"
        }
        if let why { _ = try stepUp(task, why: why) }
        return try continueWork(
            task, note: "This was sent back. Fix it in the same worktree, then hand back again:\n\(notes)")
    }

    /// An employee's ```hq-beyond block. Work that is hard goes on in the same session one size up, and from the
    /// biggest size the CEO changes the plan. Work that misses a file or a permission goes back to the CEO (finding 19).
    func beyondMe(_ task: PlanTask, text: String, worktree: URL) async throws -> Step? {
        guard config.router != nil, let block = BeyondBlock.find(in: text) else { return nil }
        let reason = store.redactor.redact(block.reason)
        let suggestion = block.suggestion.map(store.redactor.redact)
        if block.blocker.needsNewPlan {
            return try await blockedByPlan(
                task, block.blocker, reason: reason, suggestion: suggestion, worktree: worktree)
        }
        if try sizeAbove(task) != nil, try !store.decisionRights().ceoDecides(.modelSize) {
            try file(task, .size(task, reason: reason))
            return .stop
        }
        if try stepUp(task, why: "it said the task was beyond it (\(reason))") {
            return try continueWork(
                task, note: "HQ moved this task to a bigger model. Continue it from where you are and finish it.")
        }
        let ran = try lastWork(task.id)?.route
        let words = ran.map { route in
            let name = config.router?.catalog.name(route.model) ?? route.model
            return route.pinned
                ? "It ran on \(name), which you pinned for it." : "It already ran on \(name), the biggest size HQ uses."
        }
        return try await blockedByPlan(
            task, .hard, reason: reason, suggestion: suggestion, ran: words, worktree: worktree)
    }
}

/// Shortens what later runs are sent: long logs keep their start and end, earlier meeting rounds their gist.
enum Condense {
    static let noteLimit = 6_000
    static let earlierRoundLimit = 500

    static func log(_ text: String, limit: Int = noteLimit) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit / 3)
        let tail = text.suffix(limit - limit / 3)
        return "\(head)\n[… \(text.count - limit) characters left out by HQ …]\n\(tail)"
    }
}

import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

/// One task from start to done, blocked or failed: work, then for build tasks the Tech-lead review and QA, with
/// failures going back to the task's owner; then the merge into the goal branch.
struct TaskPipeline: Sendable {
    let store: HQStore
    let git: HQGit
    let executor: RunExecutor
    let clock: any EngineClock
    let config: OrchestratorConfig
    let checks: DoneWhenCheck
    let goal: GoalRecord
    var plan: Plan
    let repo: GoalRepo
    /// Every git command HQ runs for this goal goes through one lane: merges share the goal worktree.
    let lane: GitLane
    let health: StoreHealth
    var limits = AccountLimit()

    static let mergeNote = "Your branch conflicts with the goal branch"

    func run(_ id: String, as employee: String?) async {
        do {
            try update(id) { $0.employeeId = employee ?? $0.role }
            if let employee {
                let now = store.now()
                try store.write { db in try DecisionRecord.begin(db, goal: nil, task: employee, at: now) }
            }
            try await drive(id)
        } catch let error as StoreError {
            // The task's state couldn't be saved: it stays as stored and resumes once writes work again.
            health.report(error, paths: git.paths)
        } catch let error as HQGitError {
            // A git step failed (worktree, merge, lock): a card with Retry, at most twice (Orchestrator.retry).
            try? block(
                id, .git, resumePurpose: try? load(id).resumePurpose.flatMap(RunPurpose.init(rawValue:)),
                detail: String(describing: error))
        } catch {
            try? update(id) { record in
                record.detail = String(describing: error)
                record.set(.failed, at: store.now())
            }
            try? event(id, "task.failed", ["error": .string(String(describing: error))])
        }
    }

    static let limitResetNote = "Your usage limit reset. Continue where you left off."

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func drive(_ id: String) async throws {
        guard let task = plan.tasks.first(where: { $0.id == id }) else { return }
        var record = try load(id)
        let worktree = try await ensureWorktree(&record)
        var purpose = record.resumePurpose.flatMap(RunPurpose.init(rawValue:)) ?? Self.firstPurpose(task)
        if record.taskState == .asleep, let wake = record.wakeAt {
            try await clock.sleep(until: wake)
        }
        if let step = try await ownerReplans(task, record, worktree: worktree) {
            guard case .next(let next) = step else { return }
            purpose = next
            record = try load(id)
        }
        if let step = try await anotherRound(task, record, worktree: worktree) {
            if case .stop = step { return }
            record = try load(id)
        }
        if let step = try await failsPlanCheck(task, record, worktree: worktree) {
            guard case .next(let next) = step else { return }
            purpose = next
            record = try load(id)
        }
        var resume = try await resumeFor(record, worktree: worktree)
        var retries = 0
        var limitTries = 0
        var freshAfterFailedResume = false
        while true {
            let current = purpose
            let brain = try chooseBrain(task, current)
            if brain == .claudeCode { try await sleepThroughSharedLimit(id) }
            try await sleepOnLimit(id, brain)
            if try keptPaused(id, current) { return }
            // A session belongs to one tool: on another brain the task goes on in a new one, told where it stands.
            let carried = try resume.flatMap { try ranOn($0.sessionID) == brain ? nil : $0.note }
            if carried != nil { resume = nil }
            let fresh = resume == nil
            let attempt = try attemptNumber(id, current, resuming: !fresh)
            guard
                try begins(
                    id,
                    {
                        if current == .work, fresh { $0.attempt = attempt }
                        $0.wakeAt = nil
                        $0.set(current == .work ? .working : .inReview, at: store.now())
                    })
            else { return }
            record = try load(id)
            var prompt = prompt(task, purpose, notes: record.notes)
            if freshAfterFailedResume {
                prompt += "\n\nHQ couldn't resume your earlier session. Where it stands:\n"
                prompt += try await gitContext(worktree)
                if let words = Self.ownersWords(record) { prompt += "\n\n\(words)" }
                freshAfterFailedResume = false
            }
            if let carried { prompt += "\n\nYou take this over from an earlier session. Where it stands:\n\(carried)" }
            var request = RunRequest(
                goal: goal.id, task: id, role: role(task, purpose), purpose: purpose, attempt: attempt,
                prompt: prompt, workingDirectory: worktree, resume: resume)
            request.phase = task.phase
            request.brain = brain
            // Reviews and checks are other people's runs.
            if request.role == record.role { request.employee = record.employeeId }
            request.work = try await work(task, purpose, worktree: worktree)
            let asked = request
            let finished = try await withAllowedFiles(id, worktree: worktree) { try await executor.execute(asked) }
            let wasResume = resume != nil
            resume = nil
            if let session = finished.cliSessionID { try update(id) { $0.sessionId = session } }
            switch try interrupted(id, since: record) {
            case .none: break
            case .paused: return try update(id) { $0.resumePurpose = current.rawValue }
            case .stopped: return
            case .spokenTo:
                try update(id) { $0.resumePurpose = current.rawValue }
                resume = try await resumeFor(try load(id), worktree: worktree)
                continue
            }
            switch finished.outcome {
            case .finished(let text):
                try update(id) {
                    $0.resumePurpose = nil
                    $0.resumeNote = nil
                }
                switch try await afterFinished(task, purpose, text: text, worktree: worktree) {
                case .next(let next): purpose = next
                case .resumeWork:
                    purpose = .work
                    resume = try await resumeFor(try load(id), worktree: worktree)
                case .stop: return
                }
                retries = 0
            case .held(let approval):
                if try waits(for: approval, id, purpose) { return }
                resume = try await resumeFor(try load(id), worktree: worktree)
            case .limited(let resetsAt):
                switch try movesOn(task, from: brain, resetsAt: resetsAt, current) {
                case .asked: return
                case .moved:
                    resume = try await resumeFor(try load(id), worktree: worktree)
                    continue
                case .nobody: break
                }
                limitTries += 1
                guard limitTries < config.timeouts.limitRetryCardAfter else {
                    return try block(
                        id, .decision, resumePurpose: purpose,
                        detail: "The usage limit is still hit after \(limitTries) tries.")
                }
                let backoff = config.timeouts.limitRetryBackoff
                let wake =
                    resetsAt
                    ?? store.now().addingTimeInterval(backoff[min(limitTries - 1, backoff.count - 1)].timeInterval)
                if brain == .claudeCode { limits.hit(until: wake) }
                config.brains?.limit(brain, until: wake)
                try update(id) {
                    $0.wakeAt = wake
                    $0.resumePurpose = current.rawValue
                    $0.resumeNote = Self.limitResetNote
                    $0.set(.asleep, at: store.now())
                }
                try event(id, "task.asleep", ["until": .number(wake.timeIntervalSince1970)])
                try await clock.sleep(until: wake)
                resume = try await resumeFor(try load(id), worktree: worktree)
            case .crashed, .errored, .silent:
                if wasResume, !freshAfterFailedResume {
                    // `--resume` failed or the session is gone: one fresh run with a summary, and a card.
                    freshAfterFailedResume = true
                    try event(id, "session.resume_failed", ["outcome": .string(RunExecutor.name(finished.outcome))])
                    continue
                }
                retries += 1
                guard retries <= config.maxCrashRetries else {
                    return try fail(id, "The run \(RunExecutor.name(finished.outcome)) \(retries) times.")
                }
                try event(id, "task.retry", ["outcome": .string(RunExecutor.name(finished.outcome))])
                if case .errored = finished.outcome, current == .work, retries == config.maxCrashRetries,
                    try stepUp(task, why: "it got stuck: \(retries) runs ended in an error"),
                    case .resumeWork = try continueWork(
                        task, note: "Your last run ended in an error. Continue from where you are.")
                {
                    resume = try await resumeFor(try load(id), worktree: worktree)
                }
            case .handshakeFailed(let problems):
                return try block(id, .hooks, resumePurpose: nil, detail: problems.joined(separator: "\n"))
            case .overBudget:
                return try block(id, .budget, resumePurpose: purpose, detail: nil)
            }
        }
    }

    func afterVerdict(_ task: PlanTask, _ purpose: RunPurpose, text: String, worktree: URL) async throws -> Step {
        let verdict =
            HQVerdict.find(in: text)
            ?? HQVerdict(verdict: .fail, notes: "The \(purpose.rawValue) run ended without an hq-verdict block.")
        var notes = verdict.verdict == .fail ? [verdict.notes] : []
        // Review and QA never pass a build task whose branch has nothing on it (finding 4).
        if task.phase == .build, !writesDocuments(task),
            try await lane.run({ try git.commitsAhead(repo, task: task.id) }) == 0
        {
            notes.append(Self.noCommit)
        }
        if purpose == .qa {
            let outcome = await checks.check(
                task.doneWhen, in: worktree, documents: store.paths.scratch.appending(path: goal.id))
            notes += outcome.failures
            if task.phase == .build { notes += try await draftProblems(task, worktree: worktree) }
            for item in outcome.unchecked { try event(task.id, "check.unchecked", ["item": .string(item)]) }
        }
        try event(task.id, "verdict", ["purpose": .string(purpose.rawValue), "pass": .bool(notes.isEmpty)])
        if purpose == .qa, task.phase == .build {
            // Only the first verdict counts: a second try that passes isn't a first-time pass.
            let firstRound = try load(task.id).reviewRound == 0
            try config.router?.recordFirstTry(
                goal: goal, task: task.id, role: Self.role(task, .work), passed: firstRound && notes.isEmpty)
        }
        if notes.isEmpty {
            if purpose == .review, task.phase == .build { return .next(.qa) }
            try await complete(task)
            return .stop
        }
        let joined = Condense.log(notes.joined(separator: "\n"))
        // A goal-level review or QA task has no single owner to send it back to: the CEO puts the fix in the plan.
        guard task.phase == .build else {
            return try await replanned(
                task, why: "The \(purpose == .qa ? "check" : "review") of the whole goal failed:\n\(joined)",
                resumePurpose: purpose, worktree: worktree)
        }
        return try await sendBack(task, notes: joined, worktree: worktree)
    }

    /// Merges the task branch into the goal branch. A conflict only in declared files goes back once to the
    /// task's owner; any other conflict is a card listing the files and both branches.
    func complete(_ task: PlanTask) async throws {
        // Never done with work left uncommitted: HQ commits it now, or the merge below wouldn't carry it.
        if let path = try load(task.id).worktree { try await commitWork(task, worktree: URL(filePath: path)) }
        switch try await lane.run({ try git.mergeTask(repo, task: task.id) }) {
        case .merged:
            try update(task.id) {
                $0.resumePurpose = nil
                $0.resumeNote = nil
                $0.set(.done, at: store.now())
            }
            try event(task.id, "task.done", [:])
        case .conflicts(let files):
            let declared = files.allSatisfy { file in task.touches.contains { Touches.covers($0, file) } }
            let record = try load(task.id)
            let list = files.joined(separator: ", ")
            let detail = """
                Merging \(repo.taskBranch(task.id)) into \(repo.goalBranch) conflicts in: \(list). \
                Suggested owner: \(task.role).
                """
            if declared, record.notes?.hasPrefix(Self.mergeNote) != true {
                try update(task.id) {
                    $0.notes =
                        "\(Self.mergeNote) in \(list). Merge \(repo.goalBranch) into your branch, resolve and commit."
                    $0.resumePurpose = nil
                    $0.set(.planned, at: store.now())
                }
                try event(task.id, "task.merge_conflict", ["back_to_owner": .bool(true)])
            } else {
                try block(task.id, .git, resumePurpose: nil, detail: detail)
            }
        }
    }
}

import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// What `recover()` did on launch.
public struct RecoveryReport: Sendable, Equatable {
    /// Leaders of the surviving process groups HQ stopped before resuming anything.
    public var stopped: [Int32] = []
    /// Tasks that will resume their session on the next `advance`.
    public var resuming: [String] = []
    /// Goals an older HQ left without documents that later tasks need.
    public var repaired: [GoalRepair] = []
}

extension Orchestrator {
    public static let restartNote = "HQ restarted; continue where you left off."

    /// The recovery table (plan, M2), run once at launch before any `advance`:
    /// first every surviving child from the last launch is stopped (matched by PID and start time, its whole
    /// process group), so two processes never share a session; then Working and InReview tasks are set to resume
    /// their session. Planned, Paused, Blocked, Asleep, budget-paused, Done and Failed stay as they are.
    @discardableResult
    public func recover(processClock: (any EngineClock)? = nil) async throws -> RecoveryReport {
        var report = RecoveryReport()
        let survivors = try store.read { db in
            try SessionRecord.filter(Column("state") == "running").fetchAll(db)
        }
        for session in survivors {
            if let pid = session.pid, let pgid = session.pgid, let start = session.processStart {
                let identity = ProcessIdentity(pid: Int32(pid), pgid: Int32(pgid), startTime: start)
                if ProcessGroup.isAlive(identity) {
                    await ProcessGroup.stop(
                        identity, grace: config.timeouts.processGroupGrace, clock: processClock ?? clock)
                    report.stopped.append(identity.pid)
                }
            }
            var ended = session
            ended.state = "stopped"
            ended.endedAt = store.now()
            let row = ended
            try store.write { db in try row.update(db) }
        }
        let now = store.now()
        let redactor = store.redactor
        let resuming = try store.write { db -> [String] in
            var resuming: [String] = []
            for var task in try TaskRecord.fetchAll(db) where task.taskState == .working || task.taskState == .inReview
            {
                if try Self.continues(&task, db) { resuming.append("\(task.goalId)/\(task.id)") }
                task.set(.working, at: now)
                try task.update(db)
            }
            resuming += try Self.unstick(db, at: now, redactor: redactor)
            return resuming
        }
        report.repaired = try repairOlderGoals()
        let restarted = report.repaired.flatMap { repair in repair.restarted.map { "\(repair.goal)/\($0)" } }
        report.resuming = resuming.filter { !restarted.contains($0) }.sorted()
        try store.append(
            EventRecord(
                timestamp: now, kind: "engine.recovered",
                payload: JSONValue.object([
                    "stopped": .array(report.stopped.map { .number(Double($0)) }),
                    "resuming": .array(report.resuming.map { .string($0) }),
                ]).encodedString))
        return report
    }

    /// Points an interrupted task at the run it was in; true when it has a session to resume.
    static func continues(_ task: inout TaskRecord, _ db: Database) throws -> Bool {
        if task.sessionId != nil, task.resumePurpose != nil, task.resumeNote != nil { return true }
        // Not the CEO's or a colleague's side runs about the task: those aren't its own session.
        let own = [RunPurpose.work, .review, .qa].map(\.rawValue)
        let last = try SessionRecord.filter(
            Column("goal_id") == task.goalId && Column("task_id") == task.id && own.contains(Column("purpose"))
        ).order(Column("rowid").desc).fetchOne(db)
        guard let last else { return false }
        if task.resumePurpose == nil, task.resumeNote == nil {
            // Set to start afresh, and that run never began.
            if task.sessionId == nil, last.startedAt < task.updatedAt { return false }
            task.sessionId = last.cliSessionId
        }
        task.sessionId = task.sessionId ?? last.cliSessionId
        task.resumePurpose = task.resumePurpose ?? last.purpose
        guard task.sessionId != nil else { return false }
        task.resumeNote = task.resumeNote ?? restartNote
        return true
    }

    /// Blocked tasks with no open card (trial finding 16): one whose card was answered goes on with that answer, and
    /// one whose card was never filed gets it now. Returns the tasks that go on.
    static func unstick(_ db: Database, at now: Date, redactor: Redactor) throws -> [String] {
        var going: [String] = []
        for goal in try GoalRecord.filter(Column("state") == GoalState.running.rawValue).fetchAll(db) {
            for task in try TaskRecord.filter(Column("goal_id") == goal.id).fetchAll(db) {
                guard case .blocked(let reason)? = task.taskState else { continue }
                let mine = Column("goal_id") == goal.id && Column("task_id") == task.id
                var note: String?
                switch reason {
                case .approval:
                    let last = try ApprovalRecord.filter(mine).order(Column("rowid").desc).fetchOne(db)
                    if last?.state == .pending { continue }
                    note = try last.map { try resumeNote(answered: $0, db) } ?? restartNote
                case .question, .decision:
                    let last = try QuestionRecord.filter(mine).order(Column("rowid").desc).fetchOne(db)
                    if last?.state == "pending" { continue }
                    let current = reason == .question || (last?.answeredAt ?? .distantPast) >= task.updatedAt
                    note = current ? last?.answer.map { "The owner answered: \($0)" } : nil
                default: continue
                }
                if let note {
                    try resume(db, goal: goal.id, task: task.id, note: note, at: now)
                    going.append("\(goal.id)/\(task.id)")
                } else {
                    try Card.stuck(task.detail).withReplan().redacted(redactor).insert(
                        db, goal: goal.id, task: task.id, session: task.sessionId ?? "", at: now)
                }
            }
        }
        return going
    }

    /// Pauses a task: a live run is stopped and resumes its session when the owner resumes the task.
    public func pause(goal: String, task: String) async throws {
        let now = store.now()
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": task]),
                record.taskState.map({ !$0.isFinished }) ?? false
            else { return }
            record.set(.paused, at: now)
            try record.update(db)
        }
        await slots.withdraw(goal: goal, task: task)
        live.stop(goal: goal, task: task)
        try note(goal: goal, "task.paused", ["task": .string(task)])
        try record(OwnerDecision(action: .pause, task: task), goal: goal)
    }

    public func unpause(goal: String, task: String) throws {
        let now = store.now()
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": task]),
                record.taskState == .paused
            else { return }
            if let card = try Self.openCard(db, goal: goal, task: task) {
                // Its card still waits for the owner; the answer lets it go on.
                record.set(.blocked(card), at: now)
                return try record.update(db)
            }
            if record.sessionId != nil, record.resumePurpose != nil {
                record.resumeNote = record.resumeNote ?? "The owner resumed you."
            }
            record.set(record.sessionId == nil ? .planned : .working, at: now)
            try record.update(db)
        }
        try record(OwnerDecision(action: .unpause, task: task), goal: goal)
    }

    /// Why a task waits for the owner, when a card of its is open in the Inbox.
    private static func openCard(_ db: Database, goal: String, task: String) throws -> BlockReason? {
        let mine = Column("goal_id") == goal && Column("task_id") == task && Column("state") == "pending"
        if try ApprovalRecord.filter(mine).fetchCount(db) > 0 { return .approval }
        guard let question = try QuestionRecord.filter(mine).fetchOne(db) else { return nil }
        return question.kind == "decision" ? .decision : .question
    }
}

extension Orchestrator {
    public static let maxGitRetries = 2

    /// Retry on a git error card: the task goes back to work (keeping its session) on the next `advance`.
    /// At most two retries per task; after that the card stays and only Discard or a manual fix remain.
    public func retry(goal: String, task: String) throws {
        let now = store.now()
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": task]),
                record.taskState == .blocked(.git)
            else { throw OrchestratorError.noRetry("\(goal)/\(task)") }
            let used =
                try Int.fetchOne(
                    db,
                    sql: "SELECT COUNT(*) FROM events WHERE goal_id = ? AND task_id = ? AND kind = 'task.git_retry'",
                    arguments: [goal, task]) ?? 0
            guard used < Self.maxGitRetries else { throw OrchestratorError.noRetry("\(goal)/\(task)") }
            record.set(record.sessionId == nil ? .planned : .working, at: now)
            try record.update(db)
        }
        try note(goal: goal, task: task, "task.git_retry", [:])
        try record(OwnerDecision(action: .retry, task: task), goal: goal)
    }
}

import Foundation
import GRDB
import HQModel

/// Goals HQ gives itself.
public enum GoalPurpose: String, Codable, Sendable {
    /// Getting to know a project the owner added, or what changed in it (owner change 23).
    case onboarding
}

/// A row of `goals`.
public struct GoalRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "goals"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: String
    public var title: String
    public var prompt: String
    public var project: String
    public var workspaceKind: WorkspaceKind
    public var workspacePath: String?
    public var state: GoalState
    public var size: GoalSize?
    public var planJson: String?
    public var budgetToolCalls: Int?
    public var budgetTokens: Int?
    /// The goal's `GoalRepo`, as JSON (v2).
    public var repoJson: String?
    /// The goal's `Report`, as JSON, once it is ready to merge (v2).
    public var reportJson: String?
    /// The goal whose merged work this one waits for and starts from (v14).
    public var afterGoalId: String?
    /// The closed goal this one starts again (v14).
    public var restartOf: String?
    /// The brain the owner chose for this goal (v18); nil means each role's own.
    public var brain: Brain?
    /// What HQ itself gave the goal for (v19); nil for the owner's own goals.
    public var purpose: GoalPurpose?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, title: String, prompt: String, project: String = "default", workspaceKind: WorkspaceKind,
        workspacePath: String? = nil, state: GoalState = .planning, size: GoalSize? = nil, planJson: String? = nil,
        budgetToolCalls: Int? = nil, budgetTokens: Int? = nil, createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.prompt = prompt
        self.project = project
        self.workspaceKind = workspaceKind
        self.workspacePath = workspacePath
        self.state = state
        self.size = size
        self.planJson = planJson
        self.budgetToolCalls = budgetToolCalls
        self.budgetTokens = budgetTokens
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

extension GoalRecord {
    public var budget: GoalBudget {
        get { GoalBudget(toolCalls: budgetToolCalls, tokens: budgetTokens) }
        set { (budgetToolCalls, budgetTokens) = (newValue.toolCalls, newValue.tokens) }
    }
}

/// A row of `tasks`. `state` and `blockedReason` together store a `TaskState`.
public struct TaskRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "tasks"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var goalId: String
    public var id: String
    public var role: String
    public var employeeId: String?
    public var title: String
    public var phase: Phase
    public var state: String
    public var blockedReason: String?
    public var detail: String?
    public var reviewRound: Int
    public var attempt: Int
    public var branch: String?
    public var worktree: String?
    public var sessionId: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var finishedAt: Date?
    /// The purpose of the run to resume, when the task waits to continue a session (v2).
    public var resumePurpose: String?
    public var resumeNote: String?
    /// The last review or QA notes (v2).
    public var notes: String?
    /// When an asleep task wakes (v3).
    public var wakeAt: Date?
    /// The brain the task's own work runs on, once it has begun (v18).
    public var brain: Brain?

    public init(goalId: String, task: PlanTask, at date: Date) {
        self.goalId = goalId
        id = task.id
        role = task.role
        title = task.title
        phase = task.phase
        (state, blockedReason) = TaskState.planned.storage
        reviewRound = 0
        attempt = 0
        createdAt = date
        updatedAt = date
    }

    public var taskState: TaskState? { TaskState(state: state, reason: blockedReason) }

    public mutating func set(_ newState: TaskState, at date: Date) {
        (state, blockedReason) = newState.storage
        updatedAt = date
        if newState.isFinished { finishedAt = date }
    }
}

/// A row of `events`: a coarse engine event. The raw stream goes to per-session log files instead.
public struct EventRecord: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "events"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var seq: Int64?
    public var timestamp: Date
    public var goalId: String?
    public var taskId: String?
    public var sessionId: String?
    public var employeeId: String?
    public var kind: String
    public var payload: String

    public init(
        timestamp: Date, kind: String, payload: String = "{}", goalId: String? = nil, taskId: String? = nil,
        sessionId: String? = nil, employeeId: String? = nil
    ) {
        self.timestamp = timestamp
        self.kind = kind
        self.payload = payload
        self.goalId = goalId
        self.taskId = taskId
        self.sessionId = sessionId
        self.employeeId = employeeId
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { seq = inserted.rowID }
}

extension HQStore {
    /// Appends a coarse event, redacting its payload first. Returns the event's sequence number.
    @discardableResult
    public func append(_ event: EventRecord) throws -> Int64 {
        var redacted = event
        redacted.payload = redactor.redact(event.payload)
        let stored = redacted
        return try write { db in
            var row = stored
            try row.insert(db)
            return row.seq ?? 0
        }
    }

    /// Events for a goal in order.
    public func events(goal: String) throws -> [EventRecord] {
        try read { db in
            try EventRecord.filter(Column("goal_id") == goal).order(Column("seq")).fetchAll(db)
        }
    }

    public func tasks(goal: String) throws -> [TaskRecord] {
        try read { db in try TaskRecord.filter(Column("goal_id") == goal).fetchAll(db) }
    }

    public func goal(_ id: String) throws -> GoalRecord? {
        try read { db in try GoalRecord.fetchOne(db, key: id) }
    }
}

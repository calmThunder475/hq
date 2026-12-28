import Foundation
import GRDB
import HQModel

/// A row of `approvals`: a tool call waiting for the owner, shown as an Inbox card.
public struct ApprovalRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "approvals"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public enum State: String, Codable, Sendable { case pending, allowed, denied, expired }

    public var id: String
    public var sessionId: String
    public var goalId: String
    public var taskId: String
    public var tool: String
    public var summary: String
    public var inputHash: String
    public var rule: String?
    public var state: State
    public var note: String?
    public var createdAt: Date
    public var answeredAt: Date?
    /// The step that sent the call to the Inbox (`bash:ask:install`), v5.
    public var ruleId: String?
    /// The simple command "Always for this employee" would grant, when it may be offered (v5).
    public var pattern: String?
    /// The domains a network grant may name, as a JSON array (v6); nil when the call needs none.
    public var domains: String?
    /// The first lines a held Write or Edit would change, or what a held search looks for (v7).
    public var preview: String?
    /// The files HQ left out of its copy that a held call names, as a JSON array of paths in the project (v19).
    public var files: String?

    public init(
        id: String, sessionId: String, goalId: String, taskId: String, tool: String, summary: String,
        inputHash: String, rule: String?, createdAt: Date
    ) {
        self.id = id
        self.sessionId = sessionId
        self.goalId = goalId
        self.taskId = taskId
        self.tool = tool
        self.summary = summary
        self.inputHash = inputHash
        self.rule = rule
        state = .pending
        self.createdAt = createdAt
    }
}

/// A row of `grants`: what an Allow lets a session run again.
public struct GrantRecord: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "grants"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: Int64?
    /// `single`, `persistent` or `network`.
    public var kind: String
    public var sessionId: String?
    public var employeeId: String?
    public var tool: String
    public var match: String
    public var approvalId: String?
    public var createdAt: Date
    public var expiresAt: Date?
    public var usedAt: Date?
    public var revokedAt: Date?

    public init(
        kind: String, sessionId: String?, tool: String, match: String, approvalId: String?, createdAt: Date,
        expiresAt: Date?
    ) {
        self.kind = kind
        self.sessionId = sessionId
        self.tool = tool
        self.match = match
        self.approvalId = approvalId
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// A row of `questions`: an agent's question for the owner.
public struct QuestionRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "questions"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: String
    public var sessionId: String
    public var goalId: String
    public var taskId: String
    public var question: String
    public var optionsJson: String
    public var recommended: String?
    public var kind: String?
    /// `pending` or `answered`.
    public var state: String
    public var answer: String?
    public var createdAt: Date
    public var answeredAt: Date?

    public init(
        id: String, sessionId: String, goalId: String, taskId: String, question: String, optionsJson: String,
        recommended: String?, kind: String?, createdAt: Date
    ) {
        self.id = id
        self.sessionId = sessionId
        self.goalId = goalId
        self.taskId = taskId
        self.question = question
        self.optionsJson = optionsJson
        self.recommended = recommended
        self.kind = kind
        state = "pending"
        self.createdAt = createdAt
    }
}

/// A row of `sessions`: one agent process.
public struct SessionRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "sessions"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: String
    public var goalId: String
    public var taskId: String
    public var employeeId: String?
    public var purpose: String
    public var attempt: Int
    public var resumed: Bool
    public var cliSessionId: String?
    public var pid: Int?
    public var pgid: Int?
    public var processStart: Double?
    /// `running`, `ended`, `crashed`, `stopped`.
    public var state: String
    public var logPath: String?
    public var startedAt: Date
    public var endedAt: Date?
    /// When the run's SessionStart hook reached the listener (v5).
    public var handshakeAt: Date?
    /// SHA-256 of the run's session token (v5); the token itself is never stored.
    public var tokenHash: String?
    /// The router's `ModelRoute` for this run, as JSON (v8); nil when the run wasn't routed.
    public var routeJson: String?
    /// The brain it ran on (v18); older rows are Claude Code's.
    public var brain: Brain?

    public var route: ModelRoute? {
        routeJson.flatMap { try? JSONDecoder().decode(ModelRoute.self, from: Data($0.utf8)) }
    }

    public init(
        id: String, goalId: String, taskId: String, purpose: String, attempt: Int, resumed: Bool, startedAt: Date
    ) {
        self.id = id
        self.goalId = goalId
        self.taskId = taskId
        self.purpose = purpose
        self.attempt = attempt
        self.resumed = resumed
        state = "running"
        self.startedAt = startedAt
    }
}

/// A row of `usage`: tokens and tool calls from one run's `result` (eng review O6).
public struct UsageRecord: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "usage"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: Int64?
    public var timestamp: Date
    public var goalId: String?
    public var sessionId: String?
    public var employeeId: String?
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheWriteTokens: Int
    public var cacheReadTokens: Int
    public var toolCalls: Int

    public init(
        timestamp: Date, goalId: String?, sessionId: String?, inputTokens: Int, outputTokens: Int,
        cacheWriteTokens: Int, cacheReadTokens: Int, toolCalls: Int
    ) {
        self.timestamp = timestamp
        self.goalId = goalId
        self.sessionId = sessionId
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.cacheReadTokens = cacheReadTokens
        self.toolCalls = toolCalls
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// A row of `task_edges`.
public struct TaskEdgeRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "task_edges"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var goalId: String
    public var taskId: String
    public var afterTaskId: String
    /// `depends` or `serial`.
    public var kind: String

    public init(goalId: String, taskId: String, afterTaskId: String, kind: String) {
        self.goalId = goalId
        self.taskId = taskId
        self.afterTaskId = afterTaskId
        self.kind = kind
    }
}

extension HQStore {
    /// Total tool calls and tokens a goal has used so far.
    public func usageTotals(goal: String) throws -> (toolCalls: Int, tokens: Int) {
        try read { db in
            let row = try Row.fetchOne(
                db,
                sql: """
                    SELECT COALESCE(SUM(tool_calls), 0) AS calls,
                           COALESCE(SUM(input_tokens + output_tokens + cache_write_tokens + cache_read_tokens), 0)
                             AS tokens
                    FROM usage WHERE goal_id = ?
                    """, arguments: [goal])
            return (row?["calls"] ?? 0, row?["tokens"] ?? 0)
        }
    }

    /// The same against a budget, and whether a run may have used more than HQ saw.
    public func use(goal: String) throws -> GoalUse {
        let used = try usageTotals(goal: goal)
        let isIncomplete = try read { db in
            try Bool.fetchOne(
                db,
                sql: """
                    SELECT EXISTS (SELECT 1 FROM events WHERE goal_id = ? AND kind = 'run.ended'
                    AND json_extract(payload, '$.outcome') = 'safety hooks failed')
                    """, arguments: [goal])
        }
        return GoalUse(toolCalls: used.toolCalls, tokens: used.tokens, isIncomplete: isIncomplete ?? false)
    }
}

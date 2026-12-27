import Foundation
import GRDB
import HQModel

/// A row of `ceo_decisions`: something the CEO decided, so that no card reached the owner (plan part 14).
public struct DecisionRecord: Codable, Sendable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "ceo_decisions"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: Int64?
    /// Nil for the office's own decisions (hiring, training).
    public var goalId: String?
    public var taskId: String?
    public var topic: DecisionTopic
    public var question: String
    /// What there was to choose from, as a JSON list of strings.
    public var optionsJson = "[]"
    public var choice: String
    public var why: String
    /// What let the CEO decide: the goal, the plan, the handbook or an earlier answer.
    public var rule: String
    public var createdAt: Date
    /// When its effect began; from then on it can't be overturned.
    public var startedAt: Date?
    public var overturnedAt: Date?
    /// "Next time ask me" was pressed.
    public var askedForAt: Date?
    /// Everything from before the decision, as `DecisionUndo` in JSON; nil when it can't be taken back.
    public var undoJson: String?
    /// The tasks whose next run is the decision's effect, as a JSON list of ids.
    public var affectsJson = "[]"

    public init(
        topic: DecisionTopic, goal: String? = nil, task: String? = nil, question: String, options: [String] = [],
        choice: String, why: String, rule: String, at date: Date
    ) {
        self.topic = topic
        goalId = goal
        taskId = task
        self.question = question
        optionsJson = Self.json(options)
        self.choice = choice
        self.why = why
        self.rule = rule
        createdAt = date
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    public var options: [String] { (try? JSONDecoder().decode([String].self, from: Data(optionsJson.utf8))) ?? [] }
    public var canOverturn: Bool { undoJson != nil && startedAt == nil && overturnedAt == nil }

    public static func json(_ list: [String]) -> String { JSONValue.array(list.map(JSONValue.string)).encodedString }

    /// The task is about to run, so every decision behind that run has begun. Call it in the write that starts the run.
    /// With no goal, `task` is a hired copy getting its first task.
    public static func begin(_ db: Database, goal: String?, task: String, at date: Date) throws {
        try db.execute(
            sql: """
                UPDATE ceo_decisions SET started_at = ?
                WHERE goal_id IS ? AND started_at IS NULL AND overturned_at IS NULL
                  AND EXISTS (SELECT 1 FROM json_each(affects_json) WHERE value = ?)
                """, arguments: [date, goal, task])
    }
}

extension HQStore {
    /// The CEO's decisions, newest first.
    public func decisions(since: Date = .distantPast, limit: Int = 200) throws -> [DecisionRecord] {
        try read { db in
            try DecisionRecord.filter(Column("created_at") >= since).order(Column("id").desc).limit(limit).fetchAll(db)
        }
    }

    public static let rightsKey = "approvals.rights"
    /// Where "yes, for every goal" was kept before `DecisionRights`.
    static let olderWebKey = "web.always"

    /// Settings → Approvals.
    public func decisionRights() throws -> DecisionRights {
        if let rights = try setting(DecisionRights.self, Self.rightsKey) { return rights }
        var rights = DecisionRights()
        if try setting(Bool.self, Self.olderWebKey) == true { rights.hand(.web, toCEO: true) }
        return rights
    }

    public func setDecisionRights(_ rights: DecisionRights) throws { try setSetting(rights, Self.rightsKey) }
}

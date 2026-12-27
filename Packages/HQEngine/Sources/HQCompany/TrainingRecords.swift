import Foundation
import GRDB
import HQModel
import HQStore

/// One employee's session.
public struct TrainingSession: Codable, Sendable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "training_sessions"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public enum State: String, Codable, Sendable { case running, done, failed }

    public var id: Int64?
    public var employeeId: String
    public var role: String
    public var night: Night
    public var state: State
    public var startedAt: Date
    public var finishedAt: Date?
    /// What they learned, one line each, as a JSON list.
    public var learnedJson = "[]"
    /// Their notes before and after they tidied them; nil when nothing changed.
    public var notesBeforeJson: String?
    public var notesAfterJson: String?
    public var notesReverted = false

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    public var learned: [String] { Self.list(learnedJson) }
    public var notesBefore: [String]? { notesBeforeJson.map(Self.list) }
    public var notesAfter: [String]? { notesAfterJson.map(Self.list) }

    static func list(_ json: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }
    static func json(_ list: [String]) -> String { JSONValue.array(list.map(JSONValue.string)).encodedString }
}

public struct DrillScore: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "drill_scores"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var sessionId: Int64
    public var employeeId: String
    public var drill: String
    public var title: String
    public var score: Double
    public var why: String
    public var createdAt: Date

    public init(
        sessionId: Int64, employeeId: String, drill: String, title: String, score: Double, why: String,
        createdAt: Date
    ) {
        self.sessionId = sessionId
        self.employeeId = employeeId
        self.drill = drill
        self.title = title
        self.score = score
        self.why = why
        self.createdAt = createdAt
    }
}

/// A change a trainee proposes to their role card or the handbook. Nothing changes until the CEO or the
/// owner approves it; permissions and guardrails are the owner's (plan part 14).
public struct CardProposal: Codable, Sendable, Equatable, Identifiable, FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "card_proposals"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public enum Target: String, Codable, Sendable { case card, handbook }
    public enum State: String, Codable, Sendable { case pending, approved, rejected }

    public var id: Int64?
    public var sessionId: Int64
    public var role: String
    public var target: Target
    /// The words there now; empty to add `after` at the end.
    public var before: String
    public var after: String
    public var why: String
    public var state = State.pending
    public var createdAt: Date
    public var answeredAt: Date?
    /// The drill the lead wrote for it once it was approved.
    public var drill: String?
    /// When the CEO looked at it, or HQ saw that it is the owner's (plan part 14).
    public var judgedAt: Date?
    public var byCeo = false
    /// Why it waits for the owner.
    public var ownerWhy: String?

    public init(
        sessionId: Int64, role: String, target: Target, before: String, after: String, why: String, createdAt: Date
    ) {
        self.sessionId = sessionId
        self.role = role
        self.target = target
        self.before = before
        self.after = after
        self.why = why
        self.createdAt = createdAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    /// The text with the change taken out again, or nil when its words aren't there exactly once.
    public func reverted(in text: String) -> String? {
        guard !after.isEmpty else { return nil }
        let parts = text.components(separatedBy: before.isEmpty ? "\n\n" + after : after)
        return parts.count == 2 ? parts[0] + before + parts[1] : nil
    }

    /// The text with the change made, or nil when its words aren't there exactly once.
    public func applied(to text: String) -> String? {
        guard !before.isEmpty else { return text.trimmingCharacters(in: .newlines) + "\n\n" + after + "\n" }
        let parts = text.components(separatedBy: before)
        return parts.count == 2 ? parts[0] + after + parts[1] : nil
    }
}

/// One night of the rota: how many should have trained, and what cut it short.
public struct TrainingNight: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "training_nights"

    public enum Short: String, Codable, Sendable { case budget, work, limit }

    public var night: Night
    public var planned: Int
    public var short: Short?

    public init(night: Night, planned: Int, short: Short? = nil) {
        self.night = night
        self.planned = planned
        self.short = short
    }
}

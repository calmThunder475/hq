import Foundation
import GRDB
import HQModel

/// A goal whose history went to the Trash.
public struct PrunedGoal: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "pruned_goals"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var goalId: String
    public var prunedAt: Date

    public init(goalId: String, prunedAt: Date) {
        (self.goalId, self.prunedAt) = (goalId, prunedAt)
    }
}

extension HQStore {
    /// What goes. The goal, its tasks and its usage stay, so the board, the Reports and the numbers don't change.
    static let historyTables = ["events", "sessions", "approvals", "questions", "ceo_decisions"]

    /// Goals that ended before a date and still have their history.
    public func goals(endedBefore date: Date) throws -> [GoalRecord] {
        try read { db in
            let over = [GoalState.merged.rawValue, GoalState.discarded.rawValue]
            let pruned = try PrunedGoal.fetchAll(db).map(\.goalId)
            return try GoalRecord.filter(
                over.contains(Column("state")) && Column("updated_at") < date && !pruned.contains(Column("id"))
            ).order(Column("updated_at")).fetchAll(db)
        }
    }

    /// Everything the database holds about a goal, as JSON: one list of rows per table.
    public func export(goal: String) throws -> Data {
        let tables = try read { db in
            var tables = [
                "goals": try Self.rows(db, "goals", "id", goal), "tasks": try Self.rows(db, "tasks", "goal_id", goal),
                "usage": try Self.rows(db, "usage", "goal_id", goal),
            ]
            for table in Self.historyTables { tables[table] = try Self.rows(db, table, "goal_id", goal) }
            return tables
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(JSONValue.object(tables))
    }

    private static func rows(_ db: Database, _ table: String, _ column: String, _ goal: String) throws -> JSONValue {
        let rows = try Row.fetchAll(
            db, SQLRequest(sql: "SELECT * FROM \(table) WHERE \(column) = ?", arguments: [goal]))
        return .array(
            rows.map { row in
                .object(
                    row.reduce(into: [:]) { values, cell in
                        values[cell.0] =
                            switch cell.1.storage {
                            case .null: .null
                            case .int64(let number): .number(Double(number))
                            case .double(let number): .number(number)
                            case .string(let text): .string(text)
                            case .blob(let data): .string(data.base64EncodedString())
                            }
                    })
            })
    }

    /// Removes a goal's history, all of it or nothing. The caller has moved the export to the Trash.
    public func prune(_ goal: PrunedGoal) throws {
        try write { db in
            try goal.insert(db)
            for table in Self.historyTables {
                try db.execute(sql: "DELETE FROM \(table) WHERE goal_id = ?", arguments: [goal.goalId])
            }
        }
    }
}

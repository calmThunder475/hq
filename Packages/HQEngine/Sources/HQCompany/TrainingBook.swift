import Foundation
import GRDB
import HQModel
import HQStore

/// Training's records: who trained when, their scores, what they proposed, and what each night managed.
public struct TrainingBook: Sendable {
    /// Training runs belong to this goal name, which no real goal can have.
    public static let goal = "training"
    static let daysKey = "training.days"
    static let versionsKey = "training.versions"

    public let store: HQStore

    public init(store: HQStore) { self.store = store }

    /// Settings → Training → Every N days.
    public var days: Int { (try? store.setting(Int.self, Self.daysKey)) ?? Rota.standardDays }

    public func setDays(_ days: Int) throws {
        try store.setSetting(
            min(max(days, Rota.allowedDays.lowerBound), Rota.allowedDays.upperBound), Self.daysKey)
    }

    // MARK: Whose turn

    /// The night's group that hasn't had a go tonight, first in line first.
    public func waiting(on night: Night) throws -> [EmployeeRecord] {
        let days = days
        return try store.read { db in
            let staff = try EmployeeRecord.filter(Column("permanent") == true).fetchAll(db)
            let sessions = try TrainingSession.filter(Column("state") != TrainingSession.State.running.rawValue)
                .fetchAll(db)
            let last = Dictionary(
                sessions.filter { $0.state == .done }.map { ($0.employeeId, $0.night) }, uniquingKeysWith: max)
            let tried = Set(sessions.filter { $0.night == night }.map(\.employeeId))
            let hurried = Set(try String.fetchAll(db, sql: "SELECT employee_id FROM training_hurry"))
            let people = staff.map { Rota.Person(id: $0.id, last: last[$0.id], isHurried: hurried.contains($0.id)) }
            let left = max(0, Rota.group(of: staff.count, every: days) - tried.count)
            let line = Rota.line(people, on: night, every: days).filter { !tried.contains($0.id) }
            let known = Dictionary(staff.map { ($0.id, $0) }) { first, _ in first }
            return line.prefix(left).compactMap { known[$0.id] }
        }
    }

    /// How many are past their turn, and wait for the next nights.
    public func overdue(on night: Night) throws -> Int {
        let days = days
        return try store.read { db in
            let staff = try String.fetchAll(db, sql: "SELECT id FROM employees WHERE permanent")
            let rows = try TrainingSession.filter(Column("state") == TrainingSession.State.done.rawValue).fetchAll(db)
            let last = Dictionary(rows.map { ($0.employeeId, $0.night) }, uniquingKeysWith: max)
            return staff.filter { id in last[id].map { night - $0 > days } ?? false }.count
        }
    }

    public func hasBegun(_ night: Night) throws -> Bool {
        try store.read { db in try TrainingNight.fetchOne(db, key: night.day) != nil }
    }

    /// Notes tonight's group once, and why the night is short if it is.
    public func note(_ night: Night, short: TrainingNight.Short? = nil) throws {
        let staff = try store.read { db in
            try EmployeeRecord.filter(Column("permanent") == true).fetchCount(db)
        }
        let planned = Rota.group(of: staff, every: days)
        try store.write { db in
            var row = try TrainingNight.fetchOne(db, key: night.day) ?? TrainingNight(night: night, planned: planned)
            row.short = short
            try row.save(db)
        }
    }

    /// Compares the tools' versions with the ones seen last, and puts everyone who uses a changed one first in line.
    /// The first look only remembers them.
    @discardableResult
    public func see(_ versions: [String: String], users: [String: Set<String>]) throws -> Set<String> {
        let before = try store.setting([String: String].self, Self.versionsKey)
        let now = store.now()
        try store.setSetting((before ?? [:]).merging(versions) { $1 }, Self.versionsKey)
        guard let before else { return [] }
        let changed = versions.filter { tool, version in before[tool].map { $0 != version } ?? false }.keys
        let roles = changed.reduce(into: Set<String>()) { $0.formUnion(users[$1] ?? []) }
        try store.write { db in
            for role in roles {
                try db.execute(
                    sql: """
                        INSERT OR IGNORE INTO training_hurry (employee_id, created_at)
                        SELECT id, ? FROM employees WHERE role = ? AND permanent
                        """, arguments: [now, role])
            }
        }
        return roles
    }

    // MARK: Usage

    struct Usage: Equatable { var week = 0, trained = 0, session = TrainingBudget.firstGuess }

    /// Tokens of the last seven days, how many of them were training, and what a session takes.
    func usage() throws -> Usage {
        let since = store.now().addingTimeInterval(-7 * 24 * 3600)
        let tokens = "COALESCE(SUM(input_tokens + output_tokens + cache_write_tokens), 0)"
        return try store.read { db in
            var usage = Usage()
            usage.week =
                try Int.fetchOne(db, sql: "SELECT \(tokens) FROM usage WHERE timestamp > ?", arguments: [since]) ?? 0
            usage.trained =
                try Int.fetchOne(
                    db, sql: "SELECT \(tokens) FROM usage WHERE timestamp > ? AND goal_id = ?",
                    arguments: [since, Self.goal]) ?? 0
            let all = try Int.fetchOne(
                db, sql: "SELECT \(tokens) FROM usage WHERE goal_id = ?", arguments: [Self.goal])
            let sessions = try TrainingSession.filter(Column("state") == TrainingSession.State.done.rawValue)
                .fetchCount(db)
            if let all, all > 0, sessions > 0 { usage.session = all / sessions }
            return usage
        }
    }

    public func canAffordSession() throws -> Bool {
        let usage = try usage()
        return TrainingBudget.covers(week: usage.week, trained: usage.trained, session: usage.session)
    }
}

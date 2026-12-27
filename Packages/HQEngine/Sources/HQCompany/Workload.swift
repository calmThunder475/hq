import Foundation
import GRDB
import HQModel
import HQStore

/// How many tasks of one role worked and waited at one look at the board.
public struct WorkloadSample: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "workload"

    public var timestamp: Date
    public var role: String
    public var ready: Int
    public var working: Int

    public init(timestamp: Date, role: String, ready: Int, working: Int) {
        self.timestamp = timestamp
        self.role = role
        self.ready = ready
        self.working = working
    }
}

extension Company {
    static let samplesKept: TimeInterval = 7 * 24 * 3600

    /// Notes what the queue looks like, only when there is something in it, and forgets looks older than a week.
    public func note(_ queue: WorkQueue) throws {
        let now = store.now()
        let ready = Dictionary(grouping: queue.waiting, by: \.role).mapValues(\.count)
        let working = Dictionary(grouping: queue.seated, by: \.role).mapValues(\.count)
        let roles = Set(ready.keys).union(working.keys)
        guard !roles.isEmpty else { return }
        try store.write { db in
            for role in roles {
                try WorkloadSample(
                    timestamp: now, role: role, ready: ready[role] ?? 0, working: working[role] ?? 0
                ).insert(db, onConflict: .replace)
            }
            try db.execute(
                sql: "DELETE FROM workload WHERE timestamp < ?",
                arguments: [now.addingTimeInterval(-Self.samplesKept)])
        }
    }

    /// The samples of the last `hours`, oldest first.
    public func workload(hours: Double = 24) throws -> [WorkloadSample] {
        let since = store.now().addingTimeInterval(-hours * 3600)
        return try store.read { db in
            try WorkloadSample.filter(Column("timestamp") >= since).order(Column("timestamp"), Column("role"))
                .fetchAll(db)
        }
    }
}

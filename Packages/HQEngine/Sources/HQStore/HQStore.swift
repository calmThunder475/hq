import Foundation
import GRDB
import HQModel
import Synchronization

/// Store failures, each with what the owner's banner shows.
public enum StoreError: Error, Equatable, CustomStringConvertible {
    /// The pre-migration backup couldn't be written; the migration did not run.
    case backupFailed(String)
    /// The backup copy failed `PRAGMA integrity_check`; the migration did not run.
    case integrityCheckFailed(String)
    /// The data has migrations this HQ doesn't know: it was put back to an older build.
    case newerData
    /// A migration failed; the backup was restored and new starts stay paused.
    case migrationFailed(version: String, message: String)
    /// A write failed (SQLite result code and message).
    case writeFailed(code: Int32, message: String)

    public var description: String {
        switch self {
        case .backupFailed(let message): "HQ-STORE-001: couldn't back up the database before migrating: \(message)"
        case .integrityCheckFailed(let result): "HQ-STORE-002: the backup failed its integrity check: \(result)"
        case .newerData:
            "HQ-STORE-005: a newer HQ has saved this data. Nothing was changed. Install the newer HQ again."
        case .migrationFailed(let version, let message):
            "HQ-STORE-003: migration \(version) failed and the backup was restored: \(message)"
        case .writeFailed(let code, let message): "HQ-STORE-004: a database write failed (SQLite \(code)): \(message)"
        }
    }
}

/// HQ's SQLite database (GRDB, WAL). Opening it backs up and migrates; every event payload is redacted before
/// it is written.
public final class HQStore: Sendable {
    public let pool: DatabasePool
    public let paths: HQPaths
    public let redactor: Redactor
    let clock: any EngineClock
    private let writeCount = Mutex(0)
    /// How many writes there were since the store was opened: the same number means nothing has changed.
    public var writes: Int { writeCount.withLock { $0 } }

    public typealias Migration = (String, @Sendable (Database) throws -> Void)

    /// Opens (creating if needed) `paths.database`. When migrations are pending on an existing database, an
    /// online backup goes to `paths.databaseBackups` first and must pass `PRAGMA integrity_check`; if a migration
    /// then fails, the backup is restored.
    public static func open(
        paths: HQPaths, clock: any EngineClock, redactor: Redactor = Redactor(),
        migrations: [Migration] = Schema.migrations()
    ) throws -> HQStore {
        try FileManager.default.createDirectory(at: paths.dataRoot, withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        let pool = try DatabasePool(path: paths.database.path, configuration: configuration)
        var migrator = DatabaseMigrator()
        for (identifier, migrate) in migrations { migrator.registerMigration(identifier, migrate: migrate) }
        guard try !pool.read({ try migrator.hasBeenSuperseded($0) }) else { throw StoreError.newerData }
        let completed = try pool.read { try migrator.completedMigrations($0) }
        let pending = migrations.map(\.0).filter { !completed.contains($0) }
        if !pending.isEmpty {
            let backup = completed.isEmpty ? nil : try backUp(pool, paths: paths, clock: clock, before: pending[0])
            for identifier in pending {
                do {
                    try migrator.migrate(pool, upTo: identifier)
                } catch {
                    if let backup { try restore(pool, from: backup) }
                    throw StoreError.migrationFailed(version: identifier, message: String(describing: error))
                }
            }
        }
        return HQStore(pool: pool, paths: paths, redactor: redactor, clock: clock)
    }

    init(pool: DatabasePool, paths: HQPaths, redactor: Redactor, clock: any EngineClock) {
        self.pool = pool
        self.paths = paths
        self.redactor = redactor
        self.clock = clock
    }

    /// SQLite's online backup API (never a file copy, which can miss the WAL), checked with `integrity_check`.
    static func backUp(_ pool: DatabasePool, paths: HQPaths, clock: any EngineClock, before version: String) throws
        -> URL
    {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = paths.databaseBackups.appending(
            path: "hq-\(formatter.string(from: clock.now()))-before-\(version).sqlite")
        do {
            try FileManager.default.createDirectory(at: paths.databaseBackups, withIntermediateDirectories: true)
            let copy = try DatabaseQueue(path: url.path)
            try pool.backup(to: copy)
            let result = try copy.read { try String.fetchOne($0, sql: "PRAGMA integrity_check") } ?? "no result"
            try copy.close()
            guard result == "ok" else { throw StoreError.integrityCheckFailed(result) }
        } catch let error as StoreError {
            throw error
        } catch {
            throw StoreError.backupFailed(String(describing: error))
        }
        return url
    }

    static func restore(_ pool: DatabasePool, from backup: URL) throws {
        let copy = try DatabaseQueue(path: backup.path)
        try copy.backup(to: pool)
        try copy.close()
    }

    // MARK: Access

    public func read<T: Sendable>(_ body: @Sendable (Database) throws -> T) throws -> T {
        try pool.read(body)
    }

    /// Runs `body` in a write transaction. SQLite failures come back as `StoreError.writeFailed` with the code.
    public func write<T: Sendable>(_ body: @Sendable (Database) throws -> T) throws -> T {
        do {
            defer { writeCount.withLock { $0 += 1 } }
            return try pool.write(body)
        } catch let error as DatabaseError {
            throw StoreError.writeFailed(code: error.extendedResultCode.rawValue, message: error.message ?? "\(error)")
        }
    }

    /// A value kept as JSON in `settings`; nil when there is none or it can't be read.
    public func setting<Value: Decodable>(_ type: Value.Type, _ key: String) throws -> Value? {
        let json = try read { db in
            try String.fetchOne(db, sql: "SELECT value FROM settings WHERE key = ?", arguments: [key])
        }
        return json.flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
    }

    public func setSetting(_ value: some Encodable, _ key: String) throws {
        let json = String(bytes: try JSONEncoder().encode(value), encoding: .utf8) ?? "{}"
        try write { db in
            try db.execute(
                sql: """
                    INSERT INTO settings (key, value) VALUES (?, ?)
                    ON CONFLICT(key) DO UPDATE SET value = excluded.value
                    """, arguments: [key, json])
        }
    }

    public func now() -> Date { clock.now() }
}

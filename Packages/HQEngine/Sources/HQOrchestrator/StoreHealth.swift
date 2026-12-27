import Foundation
import GRDB
import HQModel
import HQStore
import Synchronization

/// What the database banner shows after a write fails (plan, M2 "Failure handling").
public struct StoreBanner: Sendable, Equatable {
    public var code: Int32
    public var message: String
    public var databasePath: String
    /// Free space on the volume holding the database, when it can be read.
    public var freeBytes: Int64?
}

/// Usage limits are account-wide: once one run hits the limit, every employee on the same brain sleeps until the
/// same wake time instead of each finding the limit again (plan, M3 "Limit detection").
final class AccountLimit: Sendable {
    private let wake = Mutex<Date?>(nil)

    /// Records a wake time; a later one wins, so nobody wakes before the limit has reset.
    func hit(until date: Date) {
        wake.withLock { current in current = max(current ?? date, date) }
    }

    /// The shared wake time, while it's still ahead.
    func wake(after now: Date) -> Date? {
        wake.withLock { current in
            guard let date = current, date > now else {
                current = nil
                return nil
            }
            return date
        }
    }
}

/// Tracks whether the database takes writes. While it doesn't, new starts pause; a probe write every 30 s,
/// backing off to every 5 min, clears it.
final class StoreHealth: Sendable {
    private let banner = Mutex<StoreBanner?>(nil)

    var current: StoreBanner? { banner.withLock { $0 } }
    var isDegraded: Bool { current != nil }

    func report(_ error: StoreError, paths: HQPaths) {
        guard case .writeFailed(let code, let message) = error else { return }
        let free = try? paths.dataRoot.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        banner.withLock {
            $0 = StoreBanner(code: code, message: message, databasePath: paths.database.path, freeBytes: free)
        }
    }

    func clear() { banner.withLock { $0 = nil } }

    /// The waits between probes: 30 s, doubling, capped at 5 min.
    static func delays(_ timeouts: Timeouts, count: Int) -> [Duration] {
        var delays: [Duration] = []
        var next = timeouts.databaseProbeFirst
        for _ in 0..<count {
            delays.append(next)
            next = min(next * 2, timeouts.databaseProbeMax)
        }
        return delays
    }
}

extension Orchestrator {
    /// The database banner, while writes are failing.
    public func databaseBanner() -> StoreBanner? { health.current }

    /// Probes with a write until one succeeds (true) or `maxTries` probes failed (false).
    public func waitForDatabase(maxTries: Int = .max) async throws -> Bool {
        guard health.isDegraded else { return true }
        for delay in StoreHealth.delays(config.timeouts, count: min(maxTries, 10_000)) {
            try await clock.sleep(for: delay)
            do {
                let now = store.now().timeIntervalSince1970
                try store.write { db in
                    try db.execute(
                        sql: "INSERT OR REPLACE INTO settings (key, value) VALUES ('engine.write_probe', ?)",
                        arguments: [String(now)])
                }
                health.clear()
                try note(goal: nil, "store.recovered", [:])
                return true
            } catch let error as StoreError {
                health.report(error, paths: git.paths)
            }
        }
        return false
    }

    /// Emergency stop: pauses every unfinished task, revokes every grant (single-use and persistent) and ends
    /// every running process group. Returns how many runs it ended.
    @discardableResult
    public func emergencyStop() async throws -> Int {
        let now = store.now()
        try store.write { db in
            for var task in try TaskRecord.fetchAll(db) where !(task.taskState?.isFinished ?? true) {
                if task.taskState != .paused {
                    task.set(.paused, at: now)
                    try task.update(db)
                }
            }
            try db.execute(sql: "UPDATE grants SET revoked_at = ? WHERE revoked_at IS NULL", arguments: [now])
        }
        await slots.withdraw()
        let ended = live.stopAll()
        try note(goal: nil, "engine.emergency_stop", ["runs": .number(Double(ended))])
        return ended
    }
}

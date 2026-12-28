import Foundation
import GRDB
import HQModel
import HQTestSupport
import Testing

@testable import HQStore

@Suite("Store")
struct HQStoreTests {
    let paths: HQPaths
    let clock = TestClock()

    init() throws { paths = try HQPaths.temporary(label: "hq-store") }

    func goal(_ id: String = "g1") -> GoalRecord {
        GoalRecord(
            id: id, title: "Demo", prompt: "Do it", workspaceKind: .none, createdAt: clock.now(), updatedAt: clock.now()
        )
    }

    func backups() throws -> [URL] {
        // A backup of a WAL database is itself in WAL mode, so `-wal`/`-shm` files may sit beside it.
        try FileManager.default.contentsOfDirectory(at: paths.databaseBackups, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "sqlite" }
    }

    @Test func freshOpenCreatesEveryTableWithoutABackup() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        let tables = try store.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT name FROM sqlite_master
                    WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'
                    """)
        }
        #expect(
            Set(tables) == [
                "goals", "tasks", "task_edges", "sessions", "events", "approvals", "grants", "questions", "usage",
                "settings", "route_results", "employees", "projects", "workload", "training_sessions", "drill_scores",
                "card_proposals", "training_nights",
                "training_hurry", "ceo_decisions", "pruned_goals", "project_folders",
            ])
        #expect(try backups().isEmpty)
    }

    @Test func pendingMigrationBacksUpFirst() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        try store.write { db in try goal().insert(db) }
        let addNote: HQStore.Migration = (
            "test-note", { db in try db.execute(sql: "ALTER TABLE goals ADD COLUMN note TEXT") }
        )
        let reopened = try HQStore.open(paths: paths, clock: clock, migrations: Schema.migrations() + [addNote])
        // An older HQ, put back by `scripts/install --back`, leaves data it doesn't know alone.
        #expect(throws: StoreError.newerData) { try HQStore.open(paths: paths, clock: clock) }
        let files = try backups()
        #expect(files.count == 1)
        #expect(files[0].lastPathComponent.hasSuffix("-before-test-note.sqlite"))
        let copy = try DatabaseQueue(path: files[0].path)
        #expect(try copy.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM goals") } == 1)
        #expect(
            try reopened.read {
                try Bool.fetchOne($0, sql: "SELECT count(*) FROM pragma_table_info('goals') WHERE name = 'note'")
            } == true)
    }

    @Test func backupKeepsWritesStillInTheWAL() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        try store.write { db in try goal().insert(db) }
        let wal = paths.database.path + "-wal"
        let walSize = try FileManager.default.attributesOfItem(atPath: wal)[.size] as? Int ?? 0
        #expect(walSize > 0, "the goal is still in the WAL, not checkpointed")

        // A plain copy of the main file alone misses the goal (here even the schema is still in the WAL).
        let bareCopy = paths.dataRoot.appending(path: "bare-copy.sqlite")
        try FileManager.default.copyItem(at: paths.database, to: bareCopy)
        let bare = try DatabaseQueue(path: bareCopy.path)
        let bareCount = try? bare.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM goals") }
        #expect(bareCount == nil || bareCount == 0)

        let addNote: HQStore.Migration = (
            "test-note", { db in try db.execute(sql: "ALTER TABLE goals ADD COLUMN note TEXT") }
        )
        _ = try HQStore.open(paths: paths, clock: clock, migrations: Schema.migrations() + [addNote])
        let backup = try DatabaseQueue(path: try #require(try backups().first).path)
        #expect(try backup.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM goals") } == 1)
        _ = store
    }

    @Test func failedMigrationRestoresTheBackup() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        try store.write { db in try goal().insert(db) }
        let deleteGoals: HQStore.Migration = ("test-delete", { db in try db.execute(sql: "DELETE FROM goals") })
        let broken: HQStore.Migration = ("test-broken", { db in try db.execute(sql: "THIS IS NOT SQL") })
        #expect {
            _ = try HQStore.open(paths: paths, clock: clock, migrations: Schema.migrations() + [deleteGoals, broken])
        } throws: { error in
            guard case StoreError.migrationFailed(let version, _) = error else { return false }
            return version == "test-broken"
        }
        let reopened = try HQStore.open(paths: paths, clock: clock)
        #expect(try reopened.goal("g1") != nil, "the delete was rolled back by the restore")
        let completed = try reopened.read { try String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations") }
        #expect(completed == Schema.migrations().map(\.0))
    }

    @Test func failedBackupStopsTheMigration() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        try store.write { db in try goal().insert(db) }
        try FileManager.default.removeItem(at: paths.databaseBackups)
        try Data().write(to: paths.databaseBackups)  // a file where the folder should be
        let addNote: HQStore.Migration = (
            "test-note", { db in try db.execute(sql: "ALTER TABLE goals ADD COLUMN note TEXT") }
        )
        #expect {
            _ = try HQStore.open(paths: paths, clock: clock, migrations: Schema.migrations() + [addNote])
        } throws: { error in
            if case StoreError.backupFailed = error { return true }
            return false
        }
        let completed = try store.read { try String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations") }
        #expect(completed == Schema.migrations().map(\.0))
    }

    @Test func eventsAreAppendOnlyAndRedacted() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        let seq = try store.append(
            EventRecord(
                timestamp: clock.now(), kind: "tool_start", payload: #"{"cmd": "export API_KEY=supersecretvalue123"}"#,
                goalId: "g1"))
        let events = try store.events(goal: "g1")
        #expect(events.map(\.seq) == [seq])
        #expect(events[0].payload == #"{"cmd": "export API_KEY=[redacted]"}"#)
        #expect(throws: StoreError.self) {
            try store.write { db in try db.execute(sql: "UPDATE events SET kind = 'x'") }
        }
        #expect(throws: StoreError.self) { try store.write { db in try db.execute(sql: "DELETE FROM events") } }
    }

    @Test func writeFailuresCarryTheSQLiteCode() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        try store.write { db in try goal().insert(db) }
        #expect {
            try store.write { db in try goal().insert(db) }
        } throws: { error in
            guard case StoreError.writeFailed(let code, _) = error else { return false }
            return code == 1555  // SQLITE_CONSTRAINT_PRIMARYKEY
        }
    }

    @Test func taskStateRoundTrips() throws {
        let store = try HQStore.open(paths: paths, clock: clock)
        let planTask = PlanTask(
            id: "t1", role: "backend-developer", title: "Build", instructions: "x", doneWhen: [.command("swift test")],
            phase: .build)
        var task = TaskRecord(goalId: "g1", task: planTask, at: clock.now())
        task.set(.blocked(.approval), at: clock.now())
        let stored = task
        try store.write { db in
            try goal().insert(db)
            try stored.insert(db)
        }
        let loaded = try #require(try store.tasks(goal: "g1").first)
        #expect(loaded.taskState == .blocked(.approval))
        for state in [TaskState.planned, .working, .inReview, .done, .paused, .asleep, .failed]
            + BlockReason.allCases.map(TaskState.blocked)
        {
            let storage = state.storage
            #expect(TaskState(state: storage.state, reason: storage.reason) == state)
        }
    }
}

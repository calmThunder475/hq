import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

@Suite("Database failures and Emergency stop")
struct FailureTests {
    @Test func aFailingWritePausesNewStartsUntilAProbeWriteSucceeds() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("happy")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        // A full disk fails every write: tasks, and the probe's settings row.
        try world.store.write { db in
            for (name, table) in [("test_full_tasks", "tasks"), ("test_full_settings", "settings")] {
                for verb in ["INSERT", "UPDATE"] {
                    try db.execute(
                        sql: """
                            CREATE TRIGGER \(name)_\(verb) BEFORE \(verb) ON \(table)
                            BEGIN SELECT RAISE(ABORT, 'simulated: database or disk is full'); END
                            """)
                }
            }
        }
        let first = try await orchestrator.advance("g1")
        guard case .databasePaused(let banner) = first else {
            Issue.record("expected the database banner, got \(first)")
            return
        }
        #expect(banner.message.contains("disk is full"))
        #expect(banner.databasePath == world.paths.database.path)
        #expect(banner.freeBytes != nil)
        // While degraded, advance starts nothing and the probe keeps failing.
        let again = try await orchestrator.advance("g1")
        #expect({ if case .databasePaused = again { true } else { false } }())
        #expect(try await orchestrator.waitForDatabase(maxTries: 2) == false)
        #expect(await orchestrator.databaseBanner() != nil)
        try world.store.write { db in
            for name in ["test_full_tasks", "test_full_settings"] {
                for verb in ["INSERT", "UPDATE"] { try db.execute(sql: "DROP TRIGGER \(name)_\(verb)") }
            }
        }
        #expect(try await orchestrator.waitForDatabase())
        #expect(await orchestrator.databaseBanner() == nil)
        let done = try await orchestrator.advance("g1")
        #expect({ if case .readyToMerge = done { true } else { false } }(), "\(done)")
    }

    @Test func pausedStartsStartNothingUntilResumed() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("happy")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        await orchestrator.pauseNewStarts("HQ-LISTENER-001: the listener is down")
        #expect(try await orchestrator.advance("g1") == .startsPaused("HQ-LISTENER-001: the listener is down"))
        #expect(try world.store.read { db in try SessionRecord.fetchCount(db) } == 0)
        await orchestrator.pauseNewStarts(nil)
        let done = try await orchestrator.advance("g1")
        #expect({ if case .readyToMerge = done { true } else { false } }(), "\(done)")
    }

    /// Found in the M3 review: a task paused (or Emergency-stopped) while asleep on a usage limit used to wake as
    /// Working and start a run at the reset.
    @Test func aTaskPausedWhileAsleepOnALimitStaysPausedAtTheReset() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("rate-limit")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        let store = world.store
        world.clock.onSleep.withLock {
            $0 = { _ in
                try? store.write { db in
                    for var task in try TaskRecord.fetchAll(db) where task.taskState == .asleep {
                        task.set(.paused, at: Date(timeIntervalSince1970: 1_800_000_000))
                        try task.update(db)
                    }
                }
            }
        }
        _ = try await orchestrator.advance("g1")
        world.clock.onSleep.withLock { $0 = nil }
        let asleepTask = try #require(
            try world.store.tasks(goal: "g1").first { $0.taskState == .paused }, "the limited task stays paused")
        let resumed = try world.store.read { db in
            try SessionRecord.filter(Column("task_id") == asleepTask.id && Column("resumed") == true).fetchCount(db)
        }
        #expect(resumed == 0, "no run started after the reset")
    }

    @Test func aUsageLimitIsSharedAndTheLatestWakeWins() {
        let limits = AccountLimit()
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(limits.wake(after: now) == nil)
        limits.hit(until: now.addingTimeInterval(600))
        limits.hit(until: now.addingTimeInterval(300))
        #expect(limits.wake(after: now) == now.addingTimeInterval(600), "nobody wakes before the reset")
        #expect(limits.wake(after: now.addingTimeInterval(601)) == nil, "a passed reset is forgotten")
        #expect(limits.wake(after: now) == nil)
    }

    @Test func probeDelaysBackOffFrom30sTo5min() {
        let delays = StoreHealth.delays(Timeouts.standard, count: 6)
        #expect(delays == [.seconds(30), .seconds(60), .seconds(120), .seconds(240), .seconds(300), .seconds(300)])
    }

    @Test func emergencyStopPausesEverythingAndRevokesEveryGrant() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("needs-approval")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        _ = try await orchestrator.advance("g1")
        let approval = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db) })
        try await orchestrator.answerApproval(approval.id, allow: true)
        try await orchestrator.emergencyStop()
        let grants = try world.store.read { db in try GrantRecord.fetchAll(db) }
        #expect(!grants.isEmpty)
        #expect(grants.allSatisfy { $0.revokedAt != nil })
        let open = try world.store.tasks(goal: "g1").filter { !($0.taskState?.isFinished ?? true) }
        #expect(!open.isEmpty)
        #expect(open.allSatisfy { $0.taskState == .paused })
        let after = try await orchestrator.advance("g1")
        #expect({ if case .readyToMerge = after { false } else { true } }(), "nothing restarts after Emergency stop")
    }
}

extension FailureTests {
    @Test func answeringAnApprovalAfterEmergencyStopKeepsTheTaskPaused() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("needs-approval")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        _ = try await orchestrator.advance("g1")
        let approval = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db) })
        try await orchestrator.emergencyStop()
        try await orchestrator.answerApproval(approval.id, allow: true)
        let task = try #require(try world.store.tasks(goal: "g1").first { $0.id == approval.taskId })
        #expect(task.taskState == .paused, "an answer is not an unpause")
        #expect(task.resumeNote?.contains("allowed") == true, "the answer waits for the unpause")
        try await orchestrator.unpause(goal: "g1", task: approval.taskId)
        let resumed = try #require(try world.store.tasks(goal: "g1").first { $0.id == approval.taskId })
        #expect(resumed.taskState == .working)
        #expect(resumed.resumeNote?.contains("allowed") == true)
    }
}

@Suite("Git error cards")
struct GitCardTests {
    /// A non-empty folder where t1's worktree goes makes `git worktree add` fail.
    func blockWorktree(_ world: World) throws -> URL {
        let spot = world.paths.worktrees.appending(path: "g1/t1")
        try FileManager.default.createDirectory(at: spot, withIntermediateDirectories: true)
        try Data("in the way".utf8).write(to: spot.appending(path: "blocker.txt"))
        return spot
    }

    func start(_ world: World) async throws -> (Orchestrator, GoalProgress) {
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("happy")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        return (orchestrator, try await orchestrator.advance("g1"))
    }

    @Test func aGitFailureIsACardAndRetryContinuesOnceFixed() async throws {
        let world = try World()
        let spot = try blockWorktree(world)
        let (orchestrator, _) = try await start(world)
        let card = try world.task("g1", "t1")
        #expect(card.taskState == .blocked(.git))
        #expect(card.detail?.contains("worktree") == true)
        try await orchestrator.retry(goal: "g1", task: "t1")
        _ = try await orchestrator.advance("g1")
        #expect(try world.task("g1", "t1").taskState == .blocked(.git))
        try FileManager.default.removeItem(at: spot)
        try await orchestrator.retry(goal: "g1", task: "t1")
        let done = try await orchestrator.advance("g1")
        #expect({ if case .readyToMerge = done { true } else { false } }(), "\(done)")
    }

    @Test func retryStopsAfterTwo() async throws {
        let world = try World()
        _ = try blockWorktree(world)
        let (orchestrator, _) = try await start(world)
        for _ in 0..<2 {
            try await orchestrator.retry(goal: "g1", task: "t1")
            _ = try await orchestrator.advance("g1")
        }
        #expect(try world.task("g1", "t1").taskState == .blocked(.git))
        await #expect(throws: OrchestratorError.noRetry("g1/t1")) {
            try await orchestrator.retry(goal: "g1", task: "t1")
        }
        await #expect(throws: OrchestratorError.noRetry("g1/t2")) {
            try await orchestrator.retry(goal: "g1", task: "t2")
        }
    }
}

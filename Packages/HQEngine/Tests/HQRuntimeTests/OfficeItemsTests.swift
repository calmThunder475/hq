import Foundation
import GRDB
import HQBuilding
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// Owner change 18: no levels, everything now, and a switch for each item.
@Suite("Office items")
struct OfficeItemsTests {
    private let all = Set(Perk.allCases)

    @Test func aNewOfficeHasEverythingAndAsksNothing() async throws {
        let rig = try OfficeRig(), office = rig.office
        #expect(try await office.building().perks == all)
        #expect(try await office.snapshot().items.isEmpty)
        #expect(try await office.scene().parcels.isEmpty)
        await rig.tearDown()
    }

    /// An HQ whose office was at level 1, with a card waiting for level 2.
    @Test func anOfficeAtLevelOneGetsEverythingAndItsCardIsGone() async throws {
        let root = URL(filePath: "/private/tmp/hq-items-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = HQPaths(dataRoot: root.appending(path: "d"), workRoot: root.appending(path: "w"))
        let before = try HQStore.open(
            paths: paths, clock: SystemClock(), migrations: Array(Schema.migrations().prefix { $0.0 != "v17" }))
        try before.write { db in
            let building = #"""
                {"version": 2, "rules": {"first": "area", "maximumLength": 2, "daysBeforeRemoval": 7}, "rows": 0,
                 "levels": [], "extras": [], "seats": {}, "workers": {}, "perks": []}
                """#
            for (key, value) in ["office.level": #"{"level": 2, "answered": []}"#, "office.building": building] {
                try db.execute(sql: "INSERT INTO settings (key, value) VALUES (?, ?)", arguments: [key, value])
            }
            try db.execute(
                sql: "INSERT INTO pruned_goals (goal_id, pruned_at, days, checks) VALUES ('old', 1, '[]', '[]')")
        }
        try before.pool.close()

        var setup = OfficeSetup(
            paths: paths, home: root, environment: ["PATH": "/usr/bin:/bin"], hook: URL(filePath: "/usr/bin/false"))
        setup.loginShell = { nil }
        let office = try Office(setup)
        #expect(try await office.building().perks == all)
        #expect(try await office.snapshot().items.isEmpty)
        let (level, pruned) = try office.store.read { db in
            (
                try String.fetchOne(db, sql: "SELECT value FROM settings WHERE key = 'office.level'"),
                try PrunedGoal.fetchAll(db).map(\.goalId)
            )
        }
        #expect(level == nil && pruned == ["old"])
    }

    @Test func aSwitchTakesAnItemAwayAndBringsItBack() async throws {
        let rig = try OfficeRig(), office = rig.office
        func isInGoTo(_ perk: Perk) async throws -> Bool {
            try await office.building().destinations().contains { $0.id == perk.rawValue }
        }
        for perk in [Perk.pool, .slide, .terrace] {
            #expect(try await isInGoTo(perk))
            try await office.setPerk(perk, false)
            #expect(try await office.building().perks == all.subtracting([perk]))
            #expect(try await !isInGoTo(perk))
            try await office.setPerk(perk, true)
            #expect(try await office.building().perks == all)
            #expect(try await isInGoTo(perk))
        }
        await rig.tearDown()
    }

    @Test func aBreakComesFromTheTaskThatWasReallyDone() async throws {
        let rig = try OfficeRig(), now = rig.office.store.now()
        try rig.office.store.write { db in
            let began = now.addingTimeInterval(-3600)
            try GoalRecord(
                id: "g0", title: "g0", prompt: "x", workspaceKind: .none, state: .merged, createdAt: began,
                updatedAt: began
            ).insert(db)
            try db.execute(
                sql: """
                    INSERT INTO sessions (id, goal_id, task_id, purpose, state, started_at, ended_at)
                    VALUES ('g0', 'g0', 't1', 'work', 'ended', ?, ?)
                    """, arguments: [began, began.addingTimeInterval(2400)])
            var task = TaskRecord(
                goalId: "g0",
                task: PlanTask(
                    id: "t1", role: "tech-lead", title: "x", instructions: "x", doneWhen: [.review("ok")],
                    phase: .build), at: now)
            task.set(.done, at: now.addingTimeInterval(-60))
            try task.insert(db)
        }
        let finish = try #require(try await rig.office.scene().finishes.first)
        #expect(finish.worker == "tech_lead" && abs(finish.seconds - 2400) < 0.01)
        await rig.tearDown()
    }
}

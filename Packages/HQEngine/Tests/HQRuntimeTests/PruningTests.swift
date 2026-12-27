import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQGit
@testable import HQRuntime

/// History is kept for a set time, then goes to the Trash with an export (M6).
@Suite("Old history")
struct PruningTests {
    private static let day = 86_400.0

    private func goal(_ rig: OfficeRig, _ id: String, _ state: GoalState, daysAgo: Double) throws {
        let store = rig.office.store, paths = store.paths, date = store.now().addingTimeInterval(-daysAgo * Self.day)
        let notes = paths.dataRoot.appending(path: "meetings/\(id).md")
        try store.write { db in
            try GoalRecord(
                id: id, title: id, prompt: "x", workspaceKind: .none, state: state, createdAt: date, updatedAt: date
            ).insert(db)
            try db.execute(
                sql: """
                    INSERT INTO sessions (id, goal_id, task_id, employee_id, purpose, state, started_at, ended_at)
                    VALUES (?, ?, 't1', 'tech-lead', 'work', 'ended', ?, ?)
                    """, arguments: ["s-\(id)", id, date, date])
            let events = [
                ("verdict", #"{"purpose": "qa", "pass": true}"#),
                ("meeting.held", JSONValue.object(["transcript": .string(notes.path)]).encodedString),
            ]
            for (kind, payload) in events {
                var event = EventRecord(timestamp: date, kind: kind, payload: payload, goalId: id, taskId: "t1")
                try event.insert(db)
            }
        }
        for file in [
            notes, paths.logs.appending(path: "sessions/\(id)/s-\(id).jsonl"),
            paths.history.appending(path: "\(id).bundle"), paths.history.appending(path: "\(id)-2.bundle"),
            paths.history.appending(path: "unpacked/\(id).git/HEAD"),
            paths.work.appending(path: "\(id)/index.html"),
        ] {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(id.utf8).write(to: file)
        }
    }

    private func names(_ folder: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    }

    @Test func aYearOldGoalGoesToTheTrashWithItsExport() async throws {
        let rig = try OfficeRig(), office = rig.office, paths = office.store.paths
        try goal(rig, "old", .merged, daysAgo: 400)
        try goal(rig, "old-2b", .merged, daysAgo: 200)
        try goal(rig, "waits", .readyToMerge, daysAgo: 500)
        let board = try await office.goals().map(\.id)

        #expect(office.historyKeep == .year)
        #expect(try await office.pruneHistory() == ["old"])

        let trash = rig.root.appending(path: "trash")
        let folder = trash.appending(path: try #require(names(trash).first))
        #expect(
            names(folder) == ["records.json", "old", "old.md", "old.bundle", "old-2.bundle", "old.git"])
        let export = try JSONDecoder().decode(
            JSONValue.self, from: Data(contentsOf: folder.appending(path: "records.json")))
        guard case .object(let tables) = export, case .array(let sessions)? = tables["sessions"],
            case .array(let events)? = tables["events"], case .array(let goals)? = tables["goals"]
        else { return #expect(Bool(false), "the export can be read") }
        #expect(sessions.count == 1 && events.count == 2 && goals.count == 1)

        // Its work, its row and the office's numbers stay; other goals keep everything.
        #expect(names(paths.work.appending(path: "old")) == ["index.html"])
        #expect(try await office.goals().map(\.id) == board)
        #expect(try office.store.events(goal: "old").isEmpty)
        #expect(try office.store.events(goal: "old-2b").count == 2 && office.store.events(goal: "waits").count == 2)
        #expect(names(paths.history).isSuperset(of: ["old-2b.bundle", "waits.bundle"]))
        #expect(!names(paths.history).contains("old.bundle"))
        #expect(try await office.history(of: "tech-lead").allSatisfy { $0.goal != "old" })
        #expect(try await office.pruneHistory().isEmpty, "once")
        #expect(throws: StoreError.self, "events of other goals stay append-only") {
            try office.store.write { db in _ = try EventRecord.filter(Column("goal_id") == "waits").deleteAll(db) }
        }
        await rig.tearDown()
    }

    @Test func theOwnerChoosesHowLong() async throws {
        let rig = try OfficeRig(), office = rig.office
        try goal(rig, "old", .discarded, daysAgo: 120)
        try office.setHistoryKeep(.forever)
        #expect(try await office.pruneHistory().isEmpty)
        try office.setHistoryKeep(.sixMonths)
        #expect(try await office.pruneHistory().isEmpty)
        try office.setHistoryKeep(.threeMonths)
        #expect(try await office.pruneHistory() == ["old"])
        await rig.tearDown()
    }

    @Test func whatCannotBeMovedIsKeptAndSaid() async throws {
        let rig = try OfficeRig { setup in setup.trash = NoTrash() }
        let office = rig.office
        try goal(rig, "old", .merged, daysAgo: 400)
        await office.tidyHistory()
        #expect(await office.notices.map(\.id) == ["history"])
        #expect(try office.store.events(goal: "old").count == 2)
        #expect(await office.dismissNotice("history"))
        await rig.tearDown()
    }

    @Test func aBundleBelongsToOneGoal() {
        #expect(HQGit.isBundle("shop.bundle", of: "shop") && HQGit.isBundle("shop-12.bundle", of: "shop"))
        #expect(!HQGit.isBundle("shop-2b.bundle", of: "shop") && !HQGit.isBundle("shopping.bundle", of: "shop"))
        #expect(!HQGit.isBundle("shop.txt", of: "shop"))
    }
}

private struct NoTrash: Trash {
    func trash(_ url: URL) throws { throw CocoaError(.fileWriteNoPermission) }
}

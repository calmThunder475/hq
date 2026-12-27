import Foundation
import HQModel
import HQStore
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

@Suite("A copy's last turn")
struct FarewellTests {
    static let lessons = """
        Bye.

        ```hq-lessons
        {"mine": ["Prices live in prices.csv"], "workspace": ["Run make check first"]}
        ```
        """

    /// A finished writing task done by a copy, with its worktree still there.
    func desk() throws -> Desk {
        let desk = Desk(try World()) { _, _ in Self.lessons }
        let store = desk.world.store
        let now = store.now()
        let folder = desk.world.paths.worktrees.appending(path: "g1/t1")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try store.write { db in
            try GoalRecord(id: "g1", title: "Site", prompt: "", workspaceKind: .none, createdAt: now, updatedAt: now)
                .insert(db)
            let plan = PlanTask(
                id: "t1", role: "content-writer", title: "Words", instructions: "", doneWhen: [.review("x")],
                phase: .build)
            var task = TaskRecord(goalId: "g1", task: plan, at: now)
            task.set(.done, at: now)
            task.worktree = folder.path
            try task.insert(db)
            var session = SessionRecord(
                id: "s1", goalId: "g1", taskId: "t1", purpose: "work", attempt: 1, resumed: false, startedAt: now)
            session.employeeId = "content-writer-2"
            session.cliSessionId = "cli-1"
            try session.insert(db)
        }
        return desk
    }

    @Test func itContinuesItsOwnSessionAndItsLessonsStayWithTheRole() async throws {
        let desk = try desk()
        let orchestrator = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world))
        #expect(try await orchestrator.sayFarewell("content-writer-2", role: "content-writer"))
        let run = try #require(desk.sent.first)
        #expect(run.resume?.sessionID == "cli-1" && run.employee == "content-writer-2")
        #expect(run.limits?.tools.contains("Write") == false, "it only talks")
        let notes = MemoryNotes(dataRoot: desk.world.paths.dataRoot)
        #expect(notes.entries(notes.role("content-writer")) == ["Prices live in prices.csv"])
        #expect(notes.entries(notes.workspace("project:default")) == ["Run make check first"])
        #expect(await orchestrator.slots.queue().seated.isEmpty)
    }

    @Test func someoneWhoNeverWorkedLeavesWithoutARun() async throws {
        let desk = try desk()
        let orchestrator = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world))
        #expect(try await orchestrator.sayFarewell("intern-2", role: "intern"))
        #expect(desk.sent.isEmpty)
        await orchestrator.pauseNewStarts("a reason")
        #expect(try await !orchestrator.sayFarewell("content-writer-2", role: "content-writer"), "it waits")
    }
}

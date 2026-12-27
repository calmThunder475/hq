import Foundation
import GRDB
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

@Suite("The demo goal")
struct DemoGoalTests {
    @Test func theDemoHoldsOnTheApprovalThenFailsQAOnceAndReachesAReport() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(try DemoGoal.adapter(clock: world.clock, git: world.git))
        let first = try await orchestrator.startDemo()
        // The approval really holds: nothing past it runs until the owner answers.
        guard case .waiting(let waiting) = first else {
            Issue.record("expected the demo to wait on its approval, got \(first)")
            return
        }
        #expect(waiting["t2"] == .blocked(.approval))
        let approval = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db) })
        #expect(approval.state == .pending)
        #expect(approval.summary.contains("npm install -g"))
        #expect(try await orchestrator.startDemo() == first, "a second start returns the same stop")

        try await orchestrator.answerApproval(approval.id, allow: true)
        let done = try await orchestrator.advance(DemoGoal.id)
        guard case .readyToMerge(let report) = done else {
            Issue.record("expected a Report, got \(done)")
            return
        }
        #expect(report.tasks.allSatisfy { $0.state == "done" })
        // QA failed once and the fix went back to the task's owner.
        let verdicts = try world.store.read { db in
            try String.fetchAll(
                db, sql: "SELECT payload FROM events WHERE task_id = 't2' AND kind = 'verdict' ORDER BY rowid")
        }
        #expect(
            verdicts == [
                #"{"pass":true,"purpose":"review"}"#, #"{"pass":false,"purpose":"qa"}"#,
                #"{"pass":true,"purpose":"review"}"#, #"{"pass":true,"purpose":"qa"}"#,
            ])
        let fixed = try String(
            contentsOf: world.paths.worktrees.appending(path: "demo/_goal/work/t2.txt"), encoding: .utf8)
        #expect(fixed == "fixed by t2\n")
        // It ran in $HQ_WORK_ROOT/demo, and the Report is on disk.
        let json = try #require(try world.store.goal(DemoGoal.id)?.repoJson)
        let repo = try JSONDecoder().decode(GoalRepo.self, from: Data(json.utf8))
        #expect(repo.repo.standardizedFileURL.path == world.paths.demo.standardizedFileURL.path)
        #expect(FileManager.default.fileExists(atPath: world.paths.reports.appending(path: "demo.md").path))
    }

    @Test func theDemoNameIsReserved() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("happy")))
        await #expect(throws: OrchestratorError.reservedGoal("demo")) {
            try await orchestrator.createGoal(
                id: "demo", title: "Mine", prompt: "Anything.", kind: .none)
        }
    }
}

import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Trial finding 23: 24 of a research goal's 32 runs went to Large, most of them for work no model could finish.
@Suite("Large is for work that needs it")
struct LargeUseTests {
    /// The trial's t3: it says what it's missing and hands back nothing. It never climbs.
    @Test func aTaskThatSaysWhatItMissesNeverClimbs() async throws {
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting { return "I don't know." }
            guard request.task == "t3" else { return NotesGoal.done(desk, request) }
            return "I couldn't write the page. docs/research.md does not exist in either place."
        }
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        #expect(progress == .waiting(["t3": .blocked(.question)]))
        #expect(desk.sent("t3").map { $0.route?.tier } == [.medium])
        #expect(try desk.world.store.events(goal: "g1").allSatisfy { $0.kind != "router.step_up" })
    }

    /// Nothing handed back, and no reason given: once more on the same model, then one size up, once.
    @Test func emptyHandsTryTheSameModelFirst() async throws {
        let desk = Desk(try World()) { desk, request in
            request.task == "t3" && desk.sent("t3").count < 3 ? "Done." : NotesGoal.done(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        guard case .readyToMerge(let report) = progress else { Issue.record("\(progress)"); return }
        #expect(desk.sent("t3").map { $0.route?.tier } == [.medium, .medium, .large])
        let line = try #require(report.large.first { $0.task == "t3" })
        #expect(line.runs == 1 && line.reason == "moved up: it handed back nothing twice")
        #expect(ReportRenderer.markdown(report).contains("### What ran on Large, and why"))
        #expect(ReportRenderer.markdown(report).contains("- t3, Task t3: 1 run, "))
    }

    @Test func aProductManagersOutlineIsNotArchitecture() {
        func kind(_ role: String) -> WorkKind {
            var task = NotesGoal.plan.tasks[1]
            task.role = role
            return WorkClassifier.work(task, purpose: .work, goalSize: .medium, realProject: false, diff: nil).kind
        }
        #expect(kind("product-manager") == .writing)
        #expect(kind("tech-lead") == .architecture)
    }

    /// Plans that fail are counted across relaunches: the third is the last until the owner answers.
    @Test func planningRunsAreCountedAndCapped() async throws {
        let desk = Desk(try World()) { _, _ in "```json\n{\"size\": \"S\"}\n```" }
        let orchestrator = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world, router: true))
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare.", kind: .none)
        let now = desk.world.clock.now()
        try desk.world.store.write { db in
            for number in 1...2 {
                var run = SessionRecord(
                    id: "old-\(number)", goalId: "g1", taskId: "plan", purpose: "plan", attempt: number, resumed: false,
                    startedAt: now)
                run.state = "ended"
                try run.insert(db)
            }
        }
        guard case .problem = try await orchestrator.advance("g1") else { Issue.record("no card"); return }
        #expect(desk.sent.count == 1, "two before the relaunch, one after")
        guard case .problem = try await orchestrator.advance("g1") else { Issue.record("no card"); return }
        #expect(desk.sent.count == 1)
        let card = try #require(try desk.world.store.read { try QuestionRecord.fetchOne($0) })
        try await desk.world.clock.sleep(for: .seconds(1))
        try await orchestrator.answerQuestion(card.id, answer: "Keep it simple.")
        _ = try await orchestrator.advance("g1")
        #expect(desk.sent.count == 4, "the owner's answer starts a new count")
        #expect(desk.sent.filter { $0.route?.tier == .large }.count == 2, "only a last try goes to Large")
    }
}

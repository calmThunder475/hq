import Foundation
import HQAdapters
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQOrchestrator

/// Regressions for the M4 trial run's findings (docs/trial-run-notes.md).
@Suite("Trial-run findings")
struct TrialFindingTests {
    /// A work run that writes files and never commits, as the real CLI's sandbox forces.
    static func writes(_ task: String, _ path: String?, occurrence: Int? = nil) -> Scenario.Script {
        Scenario.Script(
            match: .init(purpose: .work, task: task, occurrence: occurrence),
            steps: Shapes.opening(OrchestratorConfig.workTools)
                + (path.map { [Shapes.write(100, $0, "made by \(task)\n")] } ?? [])
                + [Shapes.result("Done.")])
    }

    struct Ran {
        let world: World
        let progress: GoalProgress
        let adapter: RecordingAdapter
    }

    func run(_ runs: [Scenario.Script]) async throws -> Ran {
        let world = try World()
        let adapter = RecordingAdapter(world.fake(try Shapes.scenario(runs)))
        let orchestrator = world.orchestrator(adapter)
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        return Ran(world: world, progress: try await orchestrator.advance("g1"), adapter: adapter)
    }

    func show(_ world: World, _ spec: String) throws -> String? {
        let result = try world.git.git.run(
            ["show", spec], in: world.paths.work.appending(path: "g1"), allowFailure: true)
        return result.status == 0 ? result.output : nil
    }

    /// Finding 4: HQ commits what the run left, so the task counts as done only with a real commit.
    @Test func hqCommitsWorkTheEmployeeCouldNotCommit() async throws {
        let ran = try await run([Self.writes("t2", "work/t2.txt")])
        let (world, progress) = (ran.world, ran.progress)
        guard case .readyToMerge(let report) = progress else {
            Issue.record("expected a Report, got \(progress)")
            return
        }
        #expect(report.files.map(\.path).contains("work/t2.txt"), "\(report.files.map(\.path))")
        #expect(try show(world, "hq/g1/main:work/t2.txt") == "made by t2")
        #expect(try world.store.events(goal: "g1").contains { $0.kind == "task.committed" && $0.taskId == "t2" })
        let author = try world.git.git.run(
            ["log", "-1", "--format=%an", "hq/g1/t2"], in: world.paths.work.appending(path: "g1")
        ).output
        #expect(author == "Backend developer (HQ)")
    }

    /// Finding 4: a build run that changed nothing never reaches review as done; it goes back with the reason.
    @Test func aBuildTaskWithNoCommitIsSentBack() async throws {
        let ran = try await run([
            Self.writes("t2", nil, occurrence: 1), Self.writes("t2", "work/t2.txt", occurrence: 2),
        ])
        let (progress, adapter) = (ran.progress, ran.adapter)
        guard case .readyToMerge = progress else {
            Issue.record("expected a Report, got \(progress)")
            return
        }
        let works = adapter.requests.withLock { $0 }.filter { $0.task == "t2" && $0.purpose == .work }
        #expect(works.count == 2)
        #expect(works[1].prompt.contains("No commit on the task branch"))
        let reviews = adapter.requests.withLock { $0 }.filter { $0.task == "t2" && $0.purpose == .review }
        #expect(reviews.count == 1, "the empty attempt never went to review")
    }

    /// Findings 1 and 4: a dependent task's worktree starts from the goal branch with its dependency's files.
    @Test func aDependentTaskSeesItsDependencysFiles() async throws {
        var plan = Shapes.mediumPlan(builds: 2)
        let index = try #require(plan.tasks.firstIndex { $0.id == "b2" })
        plan.tasks[index].dependsOn = ["b1"]
        plan.tasks[index].doneWhen = [.file("work/b1.txt"), .file("work/b2.txt")]
        let world = try World()
        let scenario = try Shapes.scenario([
            Shapes.planRun(try Shapes.planText(plan)), Self.writes("b1", "work/b1.txt"),
            Self.writes("b2", "work/b2.txt"),
        ])
        let orchestrator = world.orchestrator(world.fake(scenario))
        try await orchestrator.createGoal(id: "g1", title: "Two steps", prompt: "b2 needs b1.", kind: .none)
        _ = try await orchestrator.advance("g1")
        try await orchestrator.approvePlan("g1")
        let progress = try await orchestrator.advance("g1")
        guard case .readyToMerge = progress else {
            Issue.record("expected a Report, got \(progress)")
            return
        }
        #expect(try show(world, "hq/g1/b2:work/b1.txt") == "made by b1", "b2 started with b1's file")
        #expect(try show(world, "hq/g1/main:work/b2.txt") == "made by b2")
    }

    /// Finding 2: a card never reaches the Inbox with an option that widens a sandbox or permissions.
    @Test func aQuestionCardArrivesWithoutTheWideningOption() async throws {
        let block =
            #"{"question": "t5 can't see the earlier files. How should they get there?", "options": ["#
            + #"{"label": "Merge, then rerun", "detail": "fix .git read access in HQ's settings so t5 can commit"}, "#
            + #"{"label": "Pause t5"}], "recommended": "Merge, then rerun", "kind": "product"}"#
        let asks = Scenario.Script(
            match: .init(purpose: .work, task: "t2", resume: false),
            steps: Shapes.opening(OrchestratorConfig.workTools) + [
                Shapes.result("I need one answer first.\n\n```hq-question\n\(block)\n```")
            ])
        let ran = try await run([asks])
        #expect(ran.progress == .waiting(["t2": .blocked(.question)]))
        let card = try #require(try ran.world.store.read { try QuestionRecord.fetchOne($0) })
        let options = try JSONDecoder().decode([HQQuestion.Option].self, from: Data(card.optionsJson.utf8))
        #expect(options.map(\.label) == ["Pause t5"])
        #expect(card.recommended == nil)
        #expect(card.question.contains("HQ took off option Merge, then rerun"))
        #expect(try ran.world.store.events(goal: "g1").contains { $0.kind == "question.options_removed" })
    }
}

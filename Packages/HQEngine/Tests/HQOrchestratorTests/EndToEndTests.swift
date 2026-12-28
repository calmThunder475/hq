import Foundation
import GRDB
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// The M2 check: one full goal on fake employees, from the owner's prompt to a Report, in a copy of a real git
/// repo that stays untouched.
@Suite("End to end on fake employees")
struct EndToEndTests {
    /// An owner repo outside HQ's roots, with one commit and a pre-commit hook that must never run.
    func ownerRepo(_ world: World) throws -> (repo: URL, marker: URL) {
        let root = world.paths.dataRoot.deletingLastPathComponent().appending(path: "owner")
        let repo = root.appending(path: "app")
        try FileManager.default.createDirectory(at: repo.appending(path: "Sources"), withIntermediateDirectories: true)
        let git = Git(redactor: Redactor(), emptyHooks: world.paths.emptyHooks)
        for arguments in [
            ["init", "-q", "-b", "main"], ["config", "user.name", "Owner"],
            ["config", "user.email", "owner@example.invalid"], ["config", "commit.gpgsign", "false"],
        ] {
            try git.runInOwnerRepo(arguments, in: repo)
        }
        try Data("hello\n".utf8).write(to: repo.appending(path: "README.md"))
        try Data("let x = 1\n".utf8).write(to: repo.appending(path: "Sources/App.swift"))
        try git.runInOwnerRepo(["add", "-A"], in: repo)
        try git.runInOwnerRepo(["commit", "-q", "-m", "first"], in: repo)
        let marker = root.appending(path: "HOOK-RAN")
        let hook = repo.appending(path: ".git/hooks/pre-commit")
        try Data("#!/bin/sh\ntouch \"\(marker.path)\"\nexit 1\n".utf8).write(to: hook)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        return (repo, marker)
    }

    /// A medium plan with four build tasks: b2's install waits for Allow, b3 fails QA once, b4 asks a question.
    func scenario() throws -> Scenario {
        func on(_ task: String, _ script: Scenario.Script) -> Scenario.Script {
            var script = script
            script.match.task = task
            return script
        }
        let demo = try Scenario.bundled("demo").runs
        let question = try Scenario.bundled("question").runs
        var medium = Shapes.mediumPlan(builds: 4)
        medium.understood = "A small Swift app with one source file."
        let plan = Shapes.planRun(try Shapes.planText(medium))
        return try Shapes.scenario(
            [plan, on("b2", demo[1]), on("b2", demo[2]), on("b3", demo[3]), on("b3", demo[6])]
                + [on("b4", question[1]), on("b4", question[2])])
    }

    func owner(_ world: World, _ orchestrator: Orchestrator, _ first: GoalProgress) async throws -> GoalProgress {
        var progress = first
        for _ in 0..<8 {
            switch progress {
            case .awaitingPlanApproval: try await orchestrator.approvePlan("g1")
            case .waiting:
                let (approvals, questions) = try world.store.read { db in
                    (
                        try ApprovalRecord.filter(Column("state") == "pending").fetchAll(db),
                        try QuestionRecord.filter(Column("state") == "pending").fetchAll(db)
                    )
                }
                for approval in approvals { try await orchestrator.answerApproval(approval.id, allow: true) }
                for question in questions { try await orchestrator.answerQuestion(question.id, answer: "B") }
            default: return progress
            }
            progress = try await orchestrator.advance("g1")
        }
        return progress
    }

    @Test func aMediumGoalOnACopyOfTheOwnersRepoReachesAReportAndLeavesTheRepoAlone() async throws {
        let world = try World()
        let (repo, marker) = try ownerRepo(world)
        let ownerGit = Git(redactor: Redactor(), emptyHooks: world.paths.emptyHooks)
        let before = try ownerGit.runInOwnerRepo(["rev-parse", "HEAD"], in: repo).output
        let orchestrator = world.orchestrator(world.fake(try scenario()))
        try await orchestrator.createGoal(
            id: "g1", title: "Add four greetings", prompt: "Write four greeting files.", kind: .git, source: repo)
        let progress = try await owner(world, orchestrator, try await orchestrator.advance("g1"))

        guard case .readyToMerge(let report) = progress else {
            Issue.record("expected a Report, got \(progress) \(try world.store.goal("g1")?.planJson ?? "")")
            return
        }
        #expect(report.tasks.count == 10)
        #expect(report.tasks.allSatisfy { $0.state == "done" })
        // Every task that ran a work run wrote its own file (the fake's generic work run).
        let workTasks = ["think", "plan", "b1", "b2", "b3", "b4", "ship", "retro"]
        #expect(Set(report.files.map(\.path)) == Set(workTasks.map { "work/\($0).txt" }))
        #expect(report.usage.toolCalls > 0 && report.usage.tokens > 0)
        let markdown = try String(contentsOf: world.paths.reports.appending(path: "g1.md"), encoding: .utf8)
        #expect(markdown.contains("work/b3.txt"))

        // The goal branch in HQ's clone has every task's work, with the fix QA asked for and the owner's answer.
        let json = try #require(try world.store.goal("g1")?.repoJson)
        let goalRepo = try JSONDecoder().decode(GoalRepo.self, from: Data(json.utf8))
        func onGoalBranch(_ path: String) throws -> String {
            try world.git.git.run(["show", "\(goalRepo.goalBranch):\(path)"], in: goalRepo.repo).output
        }
        #expect(try onGoalBranch("work/b1.txt") == "done by b1")
        #expect(try onGoalBranch("work/b3.txt") == "fixed by b3")
        #expect(try onGoalBranch("work/b4.txt").hasPrefix("done by b4 (The owner answered: B"))
        #expect(try onGoalBranch("README.md") == "hello")

        // The plain Merge isn't for their projects: those have a sheet that says how (owner change 23).
        await #expect(throws: OrchestratorError.ownerMergeLater("g1")) { try await orchestrator.merge(goal: "g1") }
        #expect(try world.store.goal("g1")?.state == .readyToMerge)

        // Nothing reached the owner's repo: same HEAD, clean tree, no HQ branches, and their hook never ran.
        #expect(try ownerGit.runInOwnerRepo(["rev-parse", "HEAD"], in: repo).output == before)
        #expect(try ownerGit.runInOwnerRepo(["status", "--porcelain"], in: repo).output.isEmpty)
        #expect(try ownerGit.runInOwnerRepo(["branch", "--list"], in: repo).output == "* main")
        #expect(!FileManager.default.fileExists(atPath: repo.appending(path: "work").path))
        #expect(!FileManager.default.fileExists(atPath: marker.path))

        // The owner's answers and QA's failure are on the record, and the goal replays to the same states.
        let kinds = try world.store.read { db in
            try String.fetchAll(db, sql: "SELECT kind FROM events WHERE goal_id = 'g1'")
        }
        #expect(kinds.contains("approval.answered") && kinds.contains("question.answered"))
        let export = try ScenarioExporter(store: world.store).export(goal: "g1")
        let again = try World()
        let replayed = again.orchestrator(DecisionInjector.adapter(for: export, clock: again.clock, git: again.git.git))
        let last = try await DecisionInjector.replay(export, on: replayed)
        #expect(last?.label == "ready_to_merge")
        #expect(try ScenarioExporter.taskStates(goal: "g1", store: again.store) == export.taskStates)
        #expect(export.taskStates["b3"]?.filter { $0 == "working" }.count == 2, "b3 went back for the fix")
    }
}

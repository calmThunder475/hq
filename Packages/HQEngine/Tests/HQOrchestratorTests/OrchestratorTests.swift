import Foundation
import GRDB
import HQGit
import HQModel
import HQStore
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

@Suite("Orchestrator on the fake adapter", .timeLimit(.minutes(2)))
struct OrchestratorTests {
    func start(_ world: World, _ scenario: Scenario, budget: Int? = nil) async throws -> (Orchestrator, GoalProgress) {
        let orchestrator = world.orchestrator(world.fake(scenario))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none,
            budget: GoalBudget(toolCalls: budget))
        return (orchestrator, try await orchestrator.advance("g1"))
    }

    func report(_ progress: GoalProgress) throws -> Report {
        guard case .readyToMerge(let report) = progress else {
            Issue.record("expected a Report, got \(progress)")
            throw CancellationError()
        }
        return report
    }

    @Test func happyGoalReachesAReport() async throws {
        let world = try World()
        let (_, progress) = try await start(world, try Scenario.bundled("happy"))
        let report = try report(progress)
        #expect(report.tasks.map(\.state) == Array(repeating: "done", count: 5))
        #expect(report.branch == "hq/g1/main")
        #expect(Set(report.files.map(\.path)) == ["work/t1.txt", "work/t2.txt", "work/t5.txt"])
        // plan 0, t1 work 2, build work 2 + review 1 + QA 1, t3 review 1, t4 QA 1, t5 work 2
        #expect(report.usage.toolCalls == 10)
        #expect(report.usage.tokens > 0)
        let markdown = try String(contentsOf: world.paths.reports.appending(path: "g1.md"), encoding: .utf8)
        #expect(markdown.contains("- [x] Build"))
        #expect(markdown.contains("`work/t2.txt` +1 −0"))
        #expect(try world.store.goal("g1")?.state == .readyToMerge)
        let purposes = try world.store.read { db in
            try String.fetchAll(db, sql: "SELECT purpose FROM sessions WHERE task_id = 't2' ORDER BY id")
        }
        #expect(purposes == ["work", "review", "qa"])
    }

    @Test func qaFailureGoesBackToTheOwnerWithNotes() async throws {
        let world = try World()
        let (_, progress) = try await start(world, try Scenario.bundled("qa-fail-then-pass"))
        _ = try report(progress)
        let build = try world.task("g1", "t2")
        #expect(build.reviewRound == 1)
        #expect(build.attempt == 2)
        #expect(build.notes?.contains("missing the fix") == true)
        let file = try String(
            contentsOf: world.paths.worktrees.appending(path: "g1/_goal/work/t2.txt"), encoding: .utf8)
        #expect(file == "fixed by t2\n")
    }

    @Test func approvalHoldsUntilTheOwnerAllows() async throws {
        let world = try World()
        let (orchestrator, progress) = try await start(world, try Scenario.bundled("needs-approval"))
        #expect(progress == .waiting(["t2": .blocked(.approval)]))
        let approval = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db) })
        #expect(approval.state == .pending)
        #expect(approval.summary == "npm install -g left-pad")
        #expect(approval.ruleId == "bash:ask:install")
        #expect(approval.rule == "it installs packages (npm)")
        #expect(approval.pattern == "npm install -g left-pad")
        try await orchestrator.answerApproval(approval.id, allow: true)
        _ = try report(try await orchestrator.advance("g1"))
        let grant = try #require(try world.store.read { db in try GrantRecord.fetchOne(db) })
        #expect(grant.usedAt != nil)
        #expect(grant.sessionId == approval.sessionId)
        await #expect(throws: OrchestratorError.notAnswerable(approval.id)) {
            try await orchestrator.answerApproval(approval.id, allow: false)
        }
    }

    @Test func denyResumesWithTheReason() async throws {
        let world = try World()
        let (orchestrator, _) = try await start(world, try Scenario.bundled("needs-approval"))
        let approval = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db) })
        try await orchestrator.answerApproval(approval.id, allow: false, note: "use the local copy")
        let build = try world.task("g1", "t2")
        #expect(build.taskState == .working)
        #expect(build.resumeNote == "The owner denied `npm install -g left-pad`: use the local copy. Find another way.")
        #expect(try world.store.read { db in try GrantRecord.fetchCount(db) } == 0)
    }

    @Test func questionWaitsForTheAnswerAndResumesWithIt() async throws {
        let world = try World()
        let (orchestrator, progress) = try await start(world, try Scenario.bundled("question"))
        #expect(progress == .waiting(["t2": .blocked(.question)]))
        let question = try #require(try world.store.read { db in try QuestionRecord.fetchOne(db) })
        #expect(question.recommended == "A")
        #expect(question.optionsJson.contains("Plain text, one line."))
        try await orchestrator.answerQuestion(question.id, answer: "A")
        _ = try report(try await orchestrator.advance("g1"))
        let file = try String(
            contentsOf: world.paths.worktrees.appending(path: "g1/_goal/work/t2.txt"), encoding: .utf8)
        #expect(file.hasPrefix("done by t2 (The owner answered: A\n\ngit status:"))
        #expect(file.contains("Changes on this branch:"))
    }

    @Test func usageLimitSleepsUntilTheResetThenResumes() async throws {
        let world = try World()
        let (_, progress) = try await start(world, try Scenario.bundled("rate-limit"))
        _ = try report(progress)
        #expect(world.clock.now() >= Date(timeIntervalSince1970: 1_800_018_000))
        let kinds = try world.store.events(goal: "g1").map(\.kind)
        #expect(kinds.contains("task.asleep"))
        let resumed = try world.store.read { db in
            try Bool.fetchAll(db, sql: "SELECT resumed FROM sessions WHERE task_id = 't2' AND purpose = 'work'")
        }
        #expect(resumed == [false, true])
    }

    @Test func crashRetriesWithAFreshAttempt() async throws {
        let world = try World()
        let (_, progress) = try await start(world, try Scenario.bundled("crash"))
        _ = try report(progress)
        #expect(try world.task("g1", "t2").attempt == 2)
        #expect(try world.store.events(goal: "g1").contains { $0.kind == "task.retry" })
        let states = try world.store.read { db in
            try String.fetchAll(db, sql: "SELECT state FROM sessions WHERE task_id = 't2' AND purpose = 'work'")
        }
        #expect(states == ["crashed", "ended"])
    }

    @Test func budgetPausesTheGoalAndRaisingItResumes() async throws {
        let world = try World()
        let (orchestrator, progress) = try await start(world, try Scenario.bundled("happy"), budget: 3)
        #expect(progress == .budgetPaused)
        #expect(try world.store.goal("g1")?.state == .budgetPaused)
        #expect(try world.task("g1", "t2").taskState == .blocked(.budget))
        try await orchestrator.setBudget("g1", GoalBudget(toolCalls: 100))
        _ = try report(try await orchestrator.advance("g1"))
    }

    @Test func refusalAndEmptyRepliesGoStraightToAProblemCard() async throws {
        for (text, title) in [
            ("I can't help with that.", "The CEO didn't make a plan"), ("  ", "The CEO's plan was empty"),
        ] {
            let world = try World()
            let (_, progress) = try await start(world, try Shapes.scenario([Shapes.planRun(text)]))
            guard case .problem(let problem) = progress else { Issue.record("\(progress)"); continue }
            #expect(problem.title == title)
            if title.contains("didn't") { #expect(problem.detail == text) }
            let plans = try world.store.read { db in
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sessions WHERE purpose = 'plan'")
            }
            #expect(plans == 1, "no repair loop for a refusal")
        }
    }

    @Test func invalidPlansAreReaskedTwiceThenCarded() async throws {
        let world = try World()
        var bad = Shapes.mediumPlan(builds: 1)
        bad.tasks[2].dependsOn = ["t9"]
        let (_, progress) = try await start(world, try Shapes.scenario([Shapes.planRun(try Shapes.planText(bad))]))
        guard case .problem(let problem) = progress else { Issue.record("\(progress)"); return }
        #expect(problem.detail.contains(#"tasks[2].depends_on[0]: "t9": unknown task"#))
        let prompts = try world.store.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sessions WHERE purpose = 'plan'")
        }
        #expect(prompts == 3)

        let fixed = try World()
        let (_, repaired) = try await start(
            fixed,
            try Shapes.scenario([
                Shapes.planRun(try Shapes.planText(bad), attempt: 1), Shapes.planRun(#"{"size": }"#, attempt: 2),
            ]))
        _ = try report(repaired)
    }

    @Test func atMostThreeRunsAreLiveAndCostlyPlansWaitForApproval() async throws {
        let world = try World()
        let scenario = try Shapes.scenario([Shapes.planRun(try Shapes.planText(Shapes.mediumPlan(builds: 5)))])
        let counting = CountingAdapter(world.fake(scenario), wave: 3)
        let orchestrator = world.orchestrator(counting, config: OrchestratorConfig(concurrencyCap: 8))
        // 11 tasks at a first guess of 60,000 tokens each.
        var rights = DecisionRights()
        rights.usageThreshold = 600_000
        try world.store.setDecisionRights(rights)
        try await orchestrator.createGoal(id: "g1", title: "Wide", prompt: "Five parallel files.", kind: .none)
        #expect(try await orchestrator.advance("g1") == .awaitingPlanApproval)
        try await orchestrator.approvePlan("g1")
        let report = try report(try await orchestrator.advance("g1"))
        #expect(counting.peak == 3)
        #expect(report.tasks.count == 11)
        #expect(report.files.count == 9)
    }

    @Test func undeclaredConflictsBecomeACardListingTheFiles() async throws {
        let world = try World()
        let shared = Scenario.Script(
            match: .init(purpose: .work, task: nil),
            steps: Shapes.opening(OrchestratorConfig.workTools) + [
                Shapes.write(100, "work/{{task}}.txt", "{{task}}\n"),
                Shapes.write(110, "shared.txt", "from {{task}}\n"),
                Shapes.commit(120, "{{task}}"), Shapes.result("Done.", at: 200),
            ])
        let scenario = try Shapes.scenario([
            Shapes.planRun(try Shapes.planText(Shapes.mediumPlan(builds: 2))), shared,
        ])
        let orchestrator = world.orchestrator(world.fake(scenario))
        try await orchestrator.createGoal(id: "g1", title: "Clash", prompt: "Two writers.", kind: .none)
        _ = try await orchestrator.advance("g1")
        try await orchestrator.approvePlan("g1")
        let progress = try await orchestrator.advance("g1")
        guard case .waiting(let waiting) = progress else { Issue.record("\(progress)"); return }
        let blocked = try #require(waiting.first { $0.value == .blocked(.git) })
        let detail = try #require(try world.task("g1", blocked.key).detail)
        #expect(detail.contains("conflicts in: shared.txt"))
        #expect(detail.contains("hq/g1/main"))
        #expect(detail.contains("Suggested owner: backend-developer"))
    }

    @Test func aRunWithoutItsSafetySettingsIsBlockedBeforeItActs() async throws {
        let world = try World()
        let unsafe = Scenario.Script(
            match: .init(purpose: .work, task: "t1"),
            steps: Shapes.opening(OrchestratorConfig.workTools, mode: "default") + [
                Shapes.write(100, "work/t1.txt", "should not happen\n"), Shapes.result("Done."),
            ])
        let (_, progress) = try await start(world, try Shapes.scenario([unsafe]))
        #expect(progress == .waiting(["t1": .blocked(.hooks)]))
        #expect(try world.task("g1", "t1").detail?.contains("permission mode is default, not dontAsk") == true)
    }

    @Test func aReviewWithoutAVerdictFailsAndThreeRoundsGoToTheCEO() async throws {
        let world = try World()
        let silent = Scenario.Script(
            match: .init(purpose: .review, task: "t2"),
            steps: Shapes.opening(OrchestratorConfig.readTools) + [Shapes.result("Looks fine to me.")])
        let (_, progress) = try await start(world, try Shapes.scenario([silent]))
        #expect(progress == .waiting(["t2": .blocked(.decision)]))
        let build = try world.task("g1", "t2")
        #expect(build.reviewRound == 3)
        #expect(build.attempt == 3)
        #expect(build.detail?.contains("without an hq-verdict block") == true)
    }

    @Test func doneWhenCommandsAreCheckedByHQ() async throws {
        let world = try World()
        var plan = Shapes.mediumPlan(builds: 1)
        plan.tasks[2].doneWhen.append(.command("swift test"))
        let scenario = try Shapes.scenario([Shapes.planRun(try Shapes.planText(plan))])
        let failing = world.orchestrator(world.fake(scenario), commands: FixedCommands(status: 1))
        try await failing.createGoal(id: "g1", title: "Checked", prompt: "Run the tests.", kind: .none)
        _ = try await failing.advance("g1")
        try await failing.approvePlan("g1")
        #expect(try await failing.advance("g1") == .waiting(["b1": .blocked(.decision)]))
        #expect(try world.task("g1", "b1").notes?.contains("`swift test` exited 1") == true)

        let deferred = try World()
        let orchestrator = deferred.orchestrator(deferred.fake(scenario))
        try await orchestrator.createGoal(id: "g1", title: "Checked", prompt: "Run the tests.", kind: .none)
        _ = try await orchestrator.advance("g1")
        try await orchestrator.approvePlan("g1")
        let report = try report(try await orchestrator.advance("g1"))
        #expect(report.left.contains { $0.contains("`swift test` wasn't run") })
    }
}

@Suite("Orchestrator config")
struct ConfigTests {
    @Test func theConcurrencyCapStaysAtGateFour() {
        #expect(OrchestratorConfig(concurrencyCap: 10).concurrencyCap == 3)
    }
}

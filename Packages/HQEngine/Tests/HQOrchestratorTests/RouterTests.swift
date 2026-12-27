import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Owner change 7 in running goals, on scripted employees: what each run is routed to, stepping up in the same
/// session, learning, the usage window, pins and floors.
@Suite("The model router")
struct RouterTests {
    static let catalog = ModelCatalog(models: [
        CLIModel(value: "haiku", displayName: "Haiku"),
        CLIModel(
            value: "sonnet", displayName: "Sonnet", supportsEffort: true,
            supportedEffortLevels: ["low", "medium", "high"]),
        CLIModel(
            value: "opus", displayName: "Opus", supportsEffort: true,
            supportedEffortLevels: ["low", "medium", "high"]),
    ])

    struct Ran {
        let world: World
        let router: ModelRouter
        let adapter: RecordingAdapter
        let progress: GoalProgress

        /// The runs of a task's own work, in order.
        func work(_ task: String = "t2") -> [RunRequest] {
            adapter.sent.filter { $0.task == task && $0.purpose == .work }
        }

        func events(_ kind: String) throws -> [String] {
            try world.store.events(goal: "g1").filter { $0.kind == kind }.map(\.payload)
        }
    }

    func run(
        _ runs: [Scenario.Script], settings: RouterSettings = RouterSettings(), staff: StaffLibrary = StaffLibrary(),
        prepare: (ModelRouter) throws -> Void = { _ in }
    ) async throws -> Ran {
        let world = try World()
        let router = ModelRouter(store: world.store, settings: settings, catalog: Self.catalog)
        try prepare(router)
        let adapter = RecordingAdapter(world.fake(try Shapes.scenario(runs)))
        var config = OrchestratorConfig()
        config.router = router
        config.staff = staff
        let orchestrator = world.orchestrator(adapter, config: config)
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        return Ran(world: world, router: router, adapter: adapter, progress: try await orchestrator.advance("g1"))
    }

    /// The scripted CLI's name for the session of a task's nth fresh run.
    static func session(_ run: Int) -> String { "fake-g1-t2-work-\(run)" }

    static func verdict(_ purpose: RunPurpose, _ verdict: String, occurrence: Int) -> Scenario.Script {
        Scenario.Script(
            match: .init(purpose: purpose, task: "t2", occurrence: occurrence),
            steps: Shapes.opening(purpose == .qa ? OrchestratorConfig.workTools : OrchestratorConfig.readTools) + [
                Shapes.result("```hq-verdict\n{\"verdict\": \"\(verdict)\", \"notes\": \"Missing.\"}\n```")
            ])
    }

    @Test func aGoalsRunsAreRoutedByTheirWork() async throws {
        let ran = try await run([])
        guard case .readyToMerge(let report) = ran.progress else {
            Issue.record("expected a Report, got \(ran.progress)")
            return
        }
        for request in ran.adapter.sent {
            let route = try #require(request.route)
            #expect(request.limits?.model == route.model && request.limits?.effort == route.effort)
        }
        #expect(ran.adapter.sent.first?.route?.kind == .smallPlanning)
        #expect(ran.work().first?.route?.kind == .code)
        #expect(ran.work().first?.limits?.model == "sonnet")
        #expect(
            try ran.events("run.routed").count == ran.adapter.sent.count, "every choice is logged with its reason")
        let split = try #require(report.routing)
        #expect(split.saving > 0)
        #expect(ReportRenderer.markdown(report).contains("less than all on Large (estimate)"))
    }

    @Test func twoQAFailuresMoveTheSameSessionUp() async throws {
        let ran = try await run([
            Self.verdict(.qa, "fail", occurrence: 1), Self.verdict(.qa, "fail", occurrence: 2),
        ])
        let work = ran.work()
        try #require(work.map { $0.route?.tier } == [.medium, .medium, .large])
        #expect(work.map { $0.resume?.sessionID } == [nil, Self.session(1), Self.session(1)], "never restarted")
        #expect(work[2].route?.reason == "moved up: it failed QA twice")
        #expect(try ran.events("router.step_up").count == 1)
        #expect(try ran.events("router.step_up").first?.contains("it failed QA twice") == true)
        guard case .readyToMerge = ran.progress else {
            Issue.record("expected a Report, got \(ran.progress)")
            return
        }
    }

    @Test func aBeyondMeReplyMovesTheSameSessionUpWithoutAReview() async throws {
        let beyond = Scenario.Script(
            match: .init(purpose: .work, task: "t2", resume: false),
            steps: Shapes.opening(OrchestratorConfig.workTools) + [
                Shapes.result("I tried.\n\n```hq-beyond\n{\"reason\": \"the parser defeats me\"}\n```")
            ])
        let ran = try await run([beyond])
        let work = ran.work()
        try #require(work.map { $0.route?.tier } == [.medium, .large])
        #expect(work[1].resume?.sessionID == Self.session(1))
        #expect(work[1].route?.reason.contains("the parser defeats me") == true)
        #expect(work[0].prompt.contains("hq-beyond"), "employees are told how to say so")
    }

    @Test func beyondLargeAsksTheOwner() async throws {
        var settings = RouterSettings()
        settings.pins = [ModelPin(scope: .project, target: "default", model: "opus")]
        let beyond = Scenario.Script(
            match: .init(purpose: .work, task: "t2"),
            steps: Shapes.opening(OrchestratorConfig.workTools) + [
                Shapes.result("```hq-beyond\n{\"reason\": \"no idea\"}\n```")
            ])
        let ran = try await run([beyond], settings: settings)
        #expect(ran.work().count == 1, "no loop on the same model")
        let question = try #require(try ran.world.store.read { try QuestionRecord.fetchOne($0) })
        #expect(question.question.contains("can't finish \"Build it\": no idea"))
        #expect(question.question.contains("It ran on Opus, which you pinned for it."))
    }

    @Test func aStuckTaskMovesUp() async throws {
        let failing = (1...2).map { occurrence in
            Scenario.Script(
                match: .init(purpose: .work, task: "t2", occurrence: occurrence),
                steps: Shapes.opening(OrchestratorConfig.workTools) + [
                    Shapes.step(
                        400,
                        [
                            "type": "result", "subtype": "error_during_execution", "is_error": true, "num_turns": 1,
                            "session_id": "x", "result": "stuck", "usage": ["input_tokens": 1, "output_tokens": 1],
                        ])
                ])
        }
        let ran = try await run(failing)
        let work = ran.work()
        try #require(work.map { $0.route?.tier } == [.medium, .medium, .large])
        #expect(work[2].resume?.sessionID == Self.session(2))
        #expect(work[2].route?.reason.contains("it got stuck") == true)
    }

    // MARK: Learning

    func teach(_ router: ModelRouter, _ results: [Bool], tier: ModelTier, project: String = "default") throws {
        for passed in results {
            let id = UUID().uuidString
            try router.store.write { db in
                try db.execute(
                    sql: """
                        INSERT INTO route_results (goal_id, task_id, role, project, kind, tier, passed, created_at)
                        VALUES (?, 't', 'backend-developer', ?, 'code', ?, ?, 0)
                        """, arguments: [id, project, tier.rawValue, passed])
            }
        }
    }

    func request(role: String = "backend-developer") -> RunRequest {
        RunRequest(
            goal: "g1", task: "t2", role: role, purpose: .work, prompt: "x", workingDirectory: URL(filePath: "/tmp"))
    }

    @Test func fiveFirstTimePassesStepDownPerRoleAndProjectAndAMissMovesBack() throws {
        let world = try World()
        let router = ModelRouter(store: world.store, settings: RouterSettings(), catalog: Self.catalog)
        let work = Work(kind: .code)
        try teach(router, Array(repeating: true, count: 5), tier: .medium, project: "other")
        #expect(try router.route(request(), work: work, cardModel: nil).tier == .medium, "another project's results")
        try teach(router, Array(repeating: true, count: 5), tier: .medium)
        #expect(try router.route(request(), work: work, cardModel: nil).tier == .small)
        #expect(try router.route(request(role: "tech-lead"), work: work, cardModel: nil).tier == .medium)
        try teach(router, [false], tier: .small)
        #expect(try router.route(request(), work: work, cardModel: nil).tier == .medium)
    }

    @Test func onlyTheFirstQAVerdictIsRemembered() async throws {
        let clean = try await run([])
        let role = try clean.world.task("g1", "t2").role
        #expect(
            try clean.router.history(role: role, project: "default", kind: .code)
                == [FirstTry(tier: .medium, passed: true)])
        let failed = try await run([Self.verdict(.qa, "fail", occurrence: 1)])
        #expect(
            try failed.router.history(role: role, project: "default", kind: .code)
                == [FirstTry(tier: .medium, passed: false)])
        let reviewed = try await run([Self.verdict(.review, "fail", occurrence: 1)])
        #expect(
            try reviewed.router.history(role: role, project: "default", kind: .code)
                == [FirstTry(tier: .medium, passed: false)], "a pass after a send-back isn't first time")
    }

    // MARK: Usage window, pins and floors

    @Test func nearALimitTheOwnerHearsOnceAndFloorsHold() throws {
        let world = try World()
        let router = ModelRouter(store: world.store, settings: RouterSettings(), catalog: Self.catalog)
        let resets = world.store.now().addingTimeInterval(3600)
        func seen(_ share: Double) -> RateLimit {
            RateLimit(status: "allowed", resetsAt: resets, kind: "five_hour", utilization: share)
        }
        try router.observe(seen(0.5))
        #expect(try router.notices().isEmpty)
        try router.observe(seen(0.86))
        #expect(try router.notices().first?.text.contains("86% used") == true)
        #expect(try router.route(request(), work: Work(kind: .code), cardModel: nil).tier == .small)
        for kind in RouterSettings.defaultFloors.keys {
            #expect(try router.route(request(), work: Work(kind: kind), cardModel: nil).tier == .large)
        }
        try router.dismissNotice()
        try router.observe(seen(0.9))
        #expect(try router.notices().isEmpty, "one notice per window")
        try router.observe(seen(0.1))
        #expect(try router.route(request(), work: Work(kind: .code), cardModel: nil).tier == .medium)
    }

    @Test func aPinBelowAFloorIsRefusedWithAMessage() async throws {
        let ran = try await run([])
        let router = ran.router
        let security = ModelPin(scope: .employee, target: "security-engineer", model: "haiku")
        #expect(throws: RouterError.belowFloor(model: "Haiku", floor: .large, kind: .securityReview)) {
            try router.pin(security)
        }
        #expect(throws: RouterError.unknownModel("gpt")) {
            try router.pin(ModelPin(scope: .employee, target: "ceo", model: "gpt"))
        }
        #expect(router.settings.pins.isEmpty)
        try router.pin(ModelPin(scope: .task, target: "g1/t2", model: "opus"))
        try router.pin(ModelPin(scope: .task, target: "g1/t2", model: "haiku"))
        #expect(router.settings.pins.map(\.model) == ["haiku"], "a new pin replaces the old one")
        let reopened = ModelRouter(store: ran.world.store)
        #expect(reopened.settings.pins == router.settings.pins, "kept across launches")
        try router.unpin("task:g1/t2")
        #expect(router.settings.pins.isEmpty)
    }

    @Test func aPinnedTaskStaysOnItsModelAndTeachesNothing() async throws {
        let ran = try await run(
            [Self.verdict(.qa, "fail", occurrence: 1), Self.verdict(.qa, "fail", occurrence: 2)],
            prepare: { try $0.pin(ModelPin(scope: .project, target: "default", model: "haiku")) })
        #expect(ran.work().allSatisfy { $0.limits?.model == "haiku" }, "no step up over a pin")
        let role = try ran.world.task("g1", "t2").role
        #expect(try ran.router.history(role: role, project: "default", kind: .code).isEmpty)
    }

    @Test func aSmallGuessThatComesBackBiggerIsPlannedAgainOnLarge() async throws {
        let plan = Shapes.planRun(try Shapes.planText(Shapes.mediumPlan(builds: 1)))
        let ran = try await run([plan])
        let planning = ran.adapter.sent.filter { $0.purpose == .plan }
        #expect(planning.map { $0.route?.tier } == [.medium, .large])
        #expect(try ran.events("router.plan_again").count == 1)
    }
}

extension RecordingAdapter {
    var sent: [RunRequest] { requests.withLock { $0 } }
}

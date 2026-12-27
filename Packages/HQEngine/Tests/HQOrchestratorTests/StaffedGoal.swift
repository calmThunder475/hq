import Foundation
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Every run answered by one closure, with the repo's real role cards: what a run may do comes from its card, and
/// `save` stands in for a Write to the goal's documents folder.
final class Desk: AgentAdapter {
    let world: World
    let requests = Mutex<[RunRequest]>([])
    let reply: @Sendable (Desk, RunRequest) -> String

    init(_ world: World, reply: @escaping @Sendable (Desk, RunRequest) -> String) {
        self.world = world
        self.reply = reply
    }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        requests.withLock { $0.append(request) }
        let tools = Set(request.limits?.tools ?? [])
        let script = Scenario.Script(
            match: .init(), steps: Shapes.opening(tools) + [Shapes.result(reply(self, request))])
        // swiftlint:disable:next force_try
        return world.fake(try! Shapes.scenario([script])).start(request, gate: gate)
    }

    var sent: [RunRequest] { requests.withLock { $0 } }
    func sent(_ task: String, _ purpose: RunPurpose = .work) -> [RunRequest] {
        sent.filter { $0.task == task && $0.purpose == purpose }
    }

    func save(_ document: String, _ text: String = "Words. https://example.com") {
        let file = world.paths.scratch.appending(path: "g1/\(document)")
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? text.write(to: file, atomically: true, encoding: .utf8)
    }

    static let pass = "Fine.\n\n```hq-verdict\n{\"verdict\": \"pass\", \"notes\": \"\"}\n```"

    static func plan(_ plan: Plan) -> String {
        // swiftlint:disable:next force_try
        try! Shapes.planText(plan)
    }
}

/// The trial's second goal, shortened: research, a brief, a draft, a review, a fact-check, the final page.
enum NotesGoal {
    // swiftlint:disable:next function_parameter_count
    static func task(
        _ id: String, _ role: String, _ phase: Phase, _ needs: [String], _ instructions: String, makes: String?
    ) -> PlanTask {
        PlanTask(
            id: id, role: role, title: "Task \(id)", instructions: instructions, dependsOn: needs,
            doneWhen: makes.map { [.file($0)] } ?? [.review("done")], phase: phase, touches: makes.map { [$0] } ?? [])
    }

    static var plan: Plan {
        Plan(
            size: .medium, ui: false,
            tasks: [
                task(
                    "t1", "market-researcher", .think, [],
                    "Write docs/research.md. Open every page you cite; don't rely on memory.", makes: "docs/research.md"
                ),
                task(
                    "t2", "product-manager", .plan, ["t1"], "Read docs/research.md, write docs/brief.md.",
                    makes: "docs/brief.md"),
                task(
                    "t3", "content-writer", .build, ["t2"],
                    "Read docs/brief.md and docs/research.md. Write docs/draft.md. Don't search the web.",
                    makes: "docs/draft.md"),
                task(
                    "t4", "marketing-manager", .review, ["t3"], "Review docs/draft.md in docs/review.md.",
                    makes: "docs/review.md"),
                task(
                    "t5", "market-researcher", .test, ["t3"],
                    "Work from the draft and the live source pages. Write docs/check.md.", makes: "docs/check.md"),
                task(
                    "t6", "technical-writer", .ship, ["t4", "t5"], "Make docs/final.md from docs/draft.md.",
                    makes: "docs/final.md"),
                task("t7", "ceo", .reflect, ["t6"], "Give the Report as your closing message.", makes: nil),
            ])
    }

    static func config(_ world: World, router: Bool = false) -> OrchestratorConfig {
        var config = OrchestratorConfig()
        config.staff = RoleCardRunTests.staff
        config.hiredRoles = Set(RoleCardRunTests.staff.cards.keys)
        if router {
            config.router = ModelRouter(store: world.store, settings: RouterSettings(), catalog: RouterTests.catalog)
        }
        return config
    }

    /// The reply of an employee who does what the plan says; the final page goes in the worktree.
    static func done(_ desk: Desk, _ request: RunRequest) -> String {
        if request.purpose == .plan { return Desk.plan(plan) }
        if let file = plan.tasks.first(where: { $0.id == request.task })?.touches.first {
            if request.task == "t6" {
                let page = request.workingDirectory.appending(path: file)
                try? FileManager.default.createDirectory(
                    at: page.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? "Final".write(to: page, atomically: true, encoding: .utf8)
            } else if request.role != "tech-lead", request.role != "qa-engineer" {
                desk.save(file)
            }
        }
        return request.purpose == .work ? "Finished \(request.task)." : Desk.pass
    }

    static func start(_ desk: Desk, router: Bool = false) async throws -> (Orchestrator, GoalProgress) {
        let orchestrator = desk.world.orchestrator(desk, config: config(desk.world, router: router))
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
        return (orchestrator, try await orchestrator.advance("g1"))
    }
}

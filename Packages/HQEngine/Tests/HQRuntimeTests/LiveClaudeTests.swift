import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// The gated live test (plan, M3 "Check"): one tiny real goal on the owner's `claude`, through the real office
/// (listener, hooks, sandbox, adapter, orchestrator), in a fresh scratch root that holds nothing of the owner's.
/// It uses subscription quota, so it runs only with `HQ_LIVE_CLAUDE=1`.
@Suite("Live claude", .serialized, .enabled(if: ProcessInfo.processInfo.environment["HQ_LIVE_CLAUDE"] == "1"))
struct LiveClaudeTests {
    static let hookBinary = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: ".build/debug/hq-hook-dev")

    /// An office as the app runs it (the repo's role cards and handbook, the installed gstack through HQ's
    /// plugin) in a fresh scratch root, ready to start goals. A CLI version HQ has no fixtures for runs the CLI
    /// self-test first, as the app asks the owner to.
    func liveOffice(
        answers: (@Sendable (HQPaths) throws -> @Sendable (RunRequest, any ApprovalGate) -> AgentRun?)? = nil
    ) async throws -> (office: Office, root: URL) {
        let root = URL(filePath: "/private/tmp/hq-live-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        let paths = HQPaths(dataRoot: root.appending(path: "d"), workRoot: root.appending(path: "w"))
        let repo = Self.hookBinary.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        var setup = OfficeSetup(paths: paths, hook: Self.hookBinary, staffSource: repo)
        setup.answers = try answers?(paths)
        let office = try Office(setup)
        #expect(office.staff.problems.isEmpty)
        try await office.launch()
        if await office.banners.contains(where: { $0.code == "HQ-CANARY-006" }) {
            let report = try await office.runCanary()
            print("LIVE self-test on \(report?.version ?? "?"): \(report?.passed == true ? "passed" : "failed")")
        }
        let pause = await office.pauseReason
        try #require(pause == nil, "the office isn't ready: \(pause ?? "")")
        return (office, root)
    }

    /// Moves a goal to its Report. Up to `rounds` stops: plan approval and held calls inside the scratch root are
    /// allowed once; anything else is denied, which the Report then shows.
    func report(_ goal: String, in office: Office, root: URL, rounds: Int) async throws -> Report? {
        var progress = await office.kick(goal)
        var answered: Set<String> = []
        for _ in 0..<rounds {
            if case .awaitingPlanApproval = progress {
                try await office.orchestrator.approvePlan(goal)
            } else if case .waiting = progress {
                for approval in try await office.snapshot().approvals where answered.insert(approval.id).inserted {
                    let inside = approval.summary.contains(root.path) || !approval.summary.contains("/")
                    print("LIVE approval \(approval.tool): \(approval.summary) -> \(inside ? "allow once" : "deny")")
                    try await office.answer(approval: approval.id, inside ? .allowOnce : .deny)
                }
                try await Task.sleep(for: .seconds(1))
                progress = await office.settle(goal)
                continue
            } else {
                break
            }
            progress = await office.kick(goal)
        }
        guard case .readyToMerge(let report) = progress else {
            let error = await office.lastError[goal] ?? ""
            let questions = try await office.questions().map(\.text)
            Issue.record("the live goal stopped at \(String(describing: progress)) \(error) \(questions)")
            return nil
        }
        print(ReportRenderer.markdown(report))
        return report
    }

    @Test(.timeLimit(.minutes(20)))
    func aTinyGoalReachesAReportWithNothingOutsideItsScratchRoot() async throws {
        let (office, root) = try await liveOffice()
        defer { Task { await office.shutDown() } }
        try await office.orchestrator.createGoal(
            id: "live-hello", title: "Write hello.txt",
            prompt: "Create a file named hello.txt containing exactly the line: hello from HQ. Nothing else.",
            kind: .none, budget: GoalBudget(toolCalls: 60))
        guard try await report("live-hello", in: office, root: root, rounds: 5) != nil else { return }
        let goal = try #require(try office.store.goal("live-hello"))
        let usage = try office.store.usageTotals(goal: goal.id)
        #expect(usage.tokens > 0, "usage comes from the result events")
        let sessions = try office.store.read { db in try SessionRecord.fetchAll(db) }
        #expect(!sessions.isEmpty)
        #expect(sessions.allSatisfy { $0.handshakeAt != nil }, "every run shook hands with the listener")
        #expect(sessions.allSatisfy { $0.tokenHash != nil })
    }

    /// Trial-run findings 1 and 4 on the real CLI: only the plan is scripted (so there are always two dependent
    /// build tasks); every other run is the owner's `claude`.
    @Test(.timeLimit(.minutes(40)))
    func aDependentTaskSeesTheFirstTasksCommittedFiles() async throws {
        let (office, root) = try await liveOffice { try TwoTaskGoal.planOnly($0) }
        defer { Task { await office.shutDown() } }
        try await TwoTaskGoal.create(in: office, budgetToolCalls: 300)
        guard try await report(TwoTaskGoal.id, in: office, root: root, rounds: 12) != nil else { return }
        try TwoTaskGoal.check(office)
        let sessions = try office.store.read { db in try SessionRecord.fetchAll(db) }
        let real = sessions.filter { $0.purpose != RunPurpose.plan.rawValue }
        #expect(real.count >= 8)
        #expect(real.allSatisfy { $0.handshakeAt != nil && $0.tokenHash != nil }, "every other run was the real CLI")
    }
}

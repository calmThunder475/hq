import Foundation
import HQModel
import HQStore
import Testing

@testable import HQAdapters
@testable import HQApprovals
@testable import HQOrchestrator

@Suite("Training runs")
struct TrainingRunTests {
    static let learned = "Done.\n\n```hq-training\n{\"learned\": [\"One thing\"]}\n```"
    static let scores = "```hq-scores\n{\"scores\": [{\"drill\": \"a\", \"score\": 7, \"why\": \"Good\"}]}\n```"

    func brief(_ world: World, _ role: String, sites: [String] = ["swift.org"]) -> TrainingBrief {
        let drill = Drill(id: "a", title: "Fix it", task: "Fix.", fixture: "x", rubric: "- 10: secret words")
        return TrainingBrief(
            employee: role, role: role, lead: "tech-lead", night: "2026-12-24",
            folder: world.paths.scratch.appending(path: "training/2026-12-24/\(role)"), drills: [drill], notes: ["n"],
            card: "Card", handbook: "Book", sites: sites)
    }

    @Test func theTraineeWritesInTheirFolderAndTheLeadOnlyReads() async throws {
        let desk = Desk(try World()) { _, request in request.purpose == .training ? Self.learned : Self.scores }
        let orchestrator = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world, router: true))
        let brief = brief(desk.world, "mobile-developer")
        guard case .done(let learned, let scores) = try await orchestrator.train(brief) else {
            Issue.record("it didn't finish")
            return
        }
        #expect(learned.learned == ["One thing"] && learned.notes == nil)
        #expect(scores.scores.first?.score == 7)
        #expect(desk.sent.map(\.role) == ["mobile-developer", "tech-lead"])
        let (trainee, lead) = (desk.sent[0], desk.sent[1])
        #expect(Set(trainee.limits?.tools ?? []) == ["Read", "Grep", "Glob", "Edit", "Write", "WebFetch"])
        #expect(Set(lead.limits?.tools ?? []) == ["Read", "Grep", "Glob"])
        #expect(trainee.limits?.writable.allSatisfy { $0.path.hasPrefix(brief.folder.path) } == true)
        #expect(!trainee.prompt.contains("secret words") && lead.prompt.contains("secret words"))
        let exercise = try String(contentsOf: brief.folder.appending(path: "drills/a.md"), encoding: .utf8)
        #expect(!exercise.contains("secret words"))
        #expect(trainee.route?.tier == .medium)
        #expect(await orchestrator.slots.queue().seated.isEmpty)
        #expect(
            try desk.world.store.read { db in try UsageRecord.fetchAll(db) }.map(\.goalId) == ["training", "training"])
    }

    @Test func aRoleThatWorksOfflineGetsNoWeb() async throws {
        let desk = Desk(try World()) { _, _ in "No block." }
        let orchestrator = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world))
        let end = try await orchestrator.train(brief(desk.world, "data-engineer"))
        #expect(end == .failed("no hq-training block"))
        #expect(desk.sent.count == 1 && desk.sent[0].limits?.tools.contains("WebFetch") == false)
        await orchestrator.pauseNewStarts("a reason")
        #expect(try await orchestrator.train(brief(desk.world, "intern")) == .notNow)
    }

    @Test func atNightOnlyOfficialSitesOpenAndNothingWaitsForTheOwner() {
        let folder = URL(filePath: "/tmp/hq-training/a", directoryHint: .isDirectory)
        var scope = RunScope(
            goal: "training", task: "t", employee: "intern", tools: ["Read", "Write", "WebFetch"], worktree: folder)
        scope.sites = ["swift.org"]
        scope.unattended = true
        func outcome(_ tool: String, _ input: [String: JSONValue]) -> Outcome {
            DecisionEngine.evaluate(
                ToolCall(session: "s", tool: tool, input: .object(input)), scope: scope,
                state: GateState(handshake: true), grants: [])
        }
        func fetches(_ url: String) -> String { outcome("WebFetch", ["url": .string(url)]).rule }
        #expect(fetches("https://www.swift.org/blog/") == "tool:site")
        for url in ["https://notswift.org/", "http://swift.org/", "https://swift.org.evil.com/", "nonsense"] {
            guard case .deny = outcome("WebFetch", ["url": .string(url)]) else {
                Issue.record("\(url) opened")
                continue
            }
        }
        #expect(outcome("Write", ["file_path": "/tmp/hq-training/a/answers/a.md"]).rule == "path:workspace")
        #expect(outcome("Read", ["file_path": "/Users/someone/notes.txt"]).rule == "run:unattended")
    }
}

import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// Owner change 7 in the office: the list read at launch, Settings → Models, and the model line on task cards.
@Suite("Models in the office")
struct ModelsPageTests {
    static let list = ModelCatalog(
        cliVersion: "2.1.353",
        models: [
            CLIModel(value: "haiku", displayName: "Haiku"),
            CLIModel(
                value: "sonnet", displayName: "Sonnet", supportsEffort: true,
                supportedEffortLevels: ["low", "medium", "high"]),
            CLIModel(value: "opus", displayName: "Opus"),
        ])

    @Test func theListIsReadAtLaunchAndKeptWhenALaterReadFails() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let claude = try OfficeRig.standIn(in: bin, version: "2.1.353")
        let rig = try OfficeRig(claude: claude, models: Self.list)
        let before = try await rig.office.modelsPage()
        #expect(before.catalog == .aliases, "nothing read yet")
        try await rig.office.launch()
        let page = try await rig.office.modelsPage()
        #expect(page.catalog == Self.list)
        #expect(page.model(for: .large) == "opus" && page.efforts(for: .large).isEmpty)
        #expect(page.efforts(for: .medium) == [.low, .medium, .high])
        let later = ModelRouter(store: rig.office.store)
        #expect(later.catalog == Self.list, "kept for the next launch")
        await rig.tearDown()
    }

    @Test func aTaskCardSaysItsModelAndWhyBeforeAndAfterItRuns() async throws {
        let rig = try OfficeRig()
        try rig.office.router.update(catalog: Self.list)
        let task = PlanTask(
            id: "t1", role: "backend-developer", title: "Add a parser", instructions: "x", dependsOn: [],
            doneWhen: [.review("ok")], size: .small, phase: .build, skill: nil, touches: [])
        let plan = Plan(size: .small, ui: false, tasks: [task])
        let json = String(bytes: try JSONEncoder().encode(plan), encoding: .utf8)
        let now = Date(timeIntervalSince1970: 0)
        let ran = ModelRoute(
            kind: .code, tier: .large, model: "opus", effort: nil, reason: "moved up: it failed QA twice")
        let ranJSON = String(bytes: try JSONEncoder().encode(ran), encoding: .utf8)
        try rig.office.store.write { db in
            try GoalRecord(
                id: "g1", title: "Parser", prompt: "x", workspaceKind: .none, state: .running, size: .small,
                planJson: json, createdAt: now, updatedAt: now
            ).insert(db)
            try TaskRecord(goalId: "g1", task: task, at: now).insert(db)
        }
        let planned = try #require(try await rig.office.goals().first?.tasks.first)
        #expect(planned.modelLine == "Sonnet · Medium · medium effort: everyday code")
        try rig.office.store.write { db in
            var row = SessionRecord(
                id: "s1", goalId: "g1", taskId: "t1", purpose: "work", attempt: 1, resumed: false, startedAt: now)
            row.routeJson = ranJSON
            try row.insert(db)
            var usage = UsageRecord(
                timestamp: now, goalId: "g1", sessionId: "s1", inputTokens: 100, outputTokens: 20,
                cacheWriteTokens: 0, cacheReadTokens: 0, toolCalls: 1)
            try usage.insert(db)
        }
        let started = try #require(try await rig.office.goals().first?.tasks.first)
        #expect(started.modelLine == "Opus · Large: moved up: it failed QA twice")
        let split = try #require(try await rig.office.usage().first?.split)
        #expect(split.tiers == [TierUsage(tier: .large, runs: 1, tokens: 120, units: 200)])
        #expect(split.saving == 0)
        await rig.tearDown()
    }
}

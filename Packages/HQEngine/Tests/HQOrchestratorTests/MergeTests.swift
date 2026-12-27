import Foundation
import HQAdapters
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQOrchestrator

@Suite("Merge and Discard")
struct MergeTests {
    func ready() async throws -> (World, Orchestrator) {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try Scenario.bundled("happy")))
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        guard case .readyToMerge = try await orchestrator.advance("g1") else {
            Issue.record("no Report")
            throw CancellationError()
        }
        return (world, orchestrator)
    }

    @Test func mergeFastForwardsTheWorkRepoAndRetiresTheGoal() async throws {
        let (world, orchestrator) = try await ready()
        try await orchestrator.merge(goal: "g1")
        #expect(try world.store.goal("g1")?.state == .merged)
        let work = world.paths.work.appending(path: "g1")
        #expect(FileManager.default.fileExists(atPath: work.appending(path: "work/t2.txt").path), "main has the file")
        #expect(!FileManager.default.fileExists(atPath: world.paths.worktrees.appending(path: "g1").path))
        #expect(FileManager.default.fileExists(atPath: world.paths.history.appending(path: "g1.bundle").path))
        await #expect(throws: OrchestratorError.notMergeable("g1")) { try await orchestrator.merge(goal: "g1") }
    }

    @Test func discardLeavesMainAloneAndKeepsHistory() async throws {
        let (world, orchestrator) = try await ready()
        try await orchestrator.discard(goal: "g1")
        #expect(try world.store.goal("g1")?.state == .discarded)
        let work = world.paths.work.appending(path: "g1")
        #expect(!FileManager.default.fileExists(atPath: work.appending(path: "work/t2.txt").path))
        #expect(FileManager.default.fileExists(atPath: world.paths.history.appending(path: "g1.bundle").path))
        #expect(try world.store.events(goal: "g1").contains { $0.kind == "goal.discarded" })
    }
}

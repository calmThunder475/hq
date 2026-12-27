import Foundation
import HQAdapters
import HQBuilding
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// A whole recorded goal, watched as the 3D office watches it: what everyone does follows from what the engine really did.
@Suite("A goal played in the office", .serialized)
struct OfficeReplayTests {
    private struct Watcher {
        var day = OfficeDay()
        let workers = Building.opening().workers.values.sorted { $0.id < $1.id }
        var atWork: [String] = []
        var moments: [Moment] = []

        mutating func look(_ scene: OfficeScene) {
            let update = day.update(scene, workers, evening: false, now: Date())
            moments += update.moments
            // A reviewer works on someone else's task: that is a run without a job of their own.
            let busy = Set(scene.jobs.filter { $0.state != .planned }.map(\.worker) + scene.runs.map(\.worker))
            for (worker, doing) in update.doing {
                #expect(!busy.contains(worker) || !doing.mayIdle, "\(worker) has a task and idles")
                #expect(busy.contains(worker) || !doing.isBusy, "\(worker) has no task and works")
                if doing.isBusy, atWork.last != worker, !atWork.contains(worker) { atWork.append(worker) }
            }
        }
    }

    @Test func aGoalFromItsPlanToTheWall() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let claude = try OfficeRig.standIn(in: bin, version: "2.1.353"), runs = try TwoTaskGoal.workScripts()
        let rig = try OfficeRig(claude: claude, staff: EvalTests.repo) {
            // In real time: virtual time would be over before anyone could look.
            try TwoTaskGoal.scripted(runs, paths: $0, clock: SystemClock())
        }
        let office = rig.office
        try await office.launch()
        var watcher = Watcher()
        watcher.look(try await office.scene())
        try await TwoTaskGoal.create(in: office, budgetToolCalls: nil)
        let finished = Task { await office.kick(TwoTaskGoal.id) }
        for _ in 0..<3000 {
            let scene = try await office.scene()
            watcher.look(scene)
            if scene.parcels.contains(where: { $0.kind == .report }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = await finished.value
        watcher.look(try await office.scene())
        let team = ["ceo", "product_manager", "tech_lead", "backend_developer", "frontend_developer"]
        #expect(watcher.atWork.filter { $0 != "qa_engineer" } == team, "in the plan's order")
        #expect(watcher.atWork.contains("qa_engineer"))
        let handovers = watcher.moments.filter { if case .handover = $0 { true } else { false } }
        #expect(Set(handovers).count == handovers.count, "each once")
        #expect(handovers.contains(.handover(from: "backend_developer", next: "frontend_developer")))
        let ready = try await office.scene()
        #expect(ready.parcels.map(\.kind) == [.report] && ready.shipped.isEmpty)

        // Merged: one card and one celebration. After a relaunch the card is still there and nothing plays again.
        try await office.merge(TwoTaskGoal.id)
        let merged = try await office.scene()
        watcher.look(merged)
        watcher.look(merged)
        #expect(merged.shipped.map(\.id) == [TwoTaskGoal.id] && merged.parcels.isEmpty)
        #expect(watcher.moments.count { if case .shipped = $0 { true } else { false } } == 1)
        await office.shutDown()
        let again = try Office(office.setup)
        try await again.launch()
        var later = Watcher()
        later.look(try await again.scene())
        later.look(try await again.scene())
        #expect(try await again.scene().shipped == merged.shipped && later.moments.isEmpty)

        // A discarded goal hangs nothing.
        try await again.orchestrator.createGoal(
            id: "dropped", title: "Dropped", prompt: "x", kind: .none)
        try await again.discard("dropped")
        #expect(try await again.scene().shipped == merged.shipped)
        await again.shutDown()
        await rig.tearDown()
    }
}

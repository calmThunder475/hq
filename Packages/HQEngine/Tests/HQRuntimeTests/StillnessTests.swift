import Foundation
import HQModel
import Testing

@testable import HQRuntime

/// M6's CPU check: a quiet office is told by one number, so the app needn't read everything every two seconds.
@Suite("A quiet office")
struct StillnessTests {
    @Test func lookingChangesNothingAndAWriteDoes() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let runs = try TwoTaskGoal.workScripts(), claude = try OfficeRig.standIn(in: bin, version: "2.1.353")
        let rig = try OfficeRig(claude: claude, staff: EvalTests.repo) { try TwoTaskGoal.scripted(runs, paths: $0) }
        let office = rig.office
        try await office.launch()
        try await TwoTaskGoal.create(in: office, budgetToolCalls: nil)
        let moving = Task { await office.kick(TwoTaskGoal.id) }
        var sawMovement = false
        for _ in 0..<2000 where !sawMovement {
            sawMovement = await office.stillness == nil
            await Task.yield()
        }
        #expect(sawMovement, "a goal on its way is not quiet")
        _ = await moving.value
        for _ in 0..<500 where await office.stillness == nil { try await Task.sleep(for: .milliseconds(10)) }
        // The first look may tidy up; from the second on nothing is written.
        try await look(at: office)
        let before = try #require(await office.stillness)
        for _ in 1...3 { try await look(at: office) }
        #expect(await office.stillness == before)
        try await office.setDecisionRights(office.decisionRights)
        #expect(await office.stillness != before)
        await rig.tearDown()
    }

    /// Everything the app reads on each look.
    private func look(at office: Office) async throws {
        await office.checkReserve()
        _ = try await office.goals()
        _ = try await office.questions()
        _ = try await office.usage()
        _ = try await office.modelsPage()
        _ = try await office.decisions()
        _ = try await office.snapshot()
        _ = try await office.trainingReport()
        _ = try await office.names()
        _ = try await office.scene()
        _ = try await office.building()
    }
}

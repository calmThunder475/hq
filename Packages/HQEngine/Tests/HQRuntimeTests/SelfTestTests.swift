import Foundation
import Testing

@testable import HQCanary
@testable import HQRuntime

/// Trial finding 21: a Claude Code update tests itself; the owner hears only when it fails, unless they want to be
/// asked first.
@Suite("A new Claude Code version tests itself", .serialized)
struct SelfTestTests {
    func office(asks: Bool, signedIn: Bool = true) throws -> OfficeRig {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        let claude = try OfficeRig.standIn(in: bin, version: "9.9.9")
        return try OfficeRig(claude: claude, asks: asks, signedIn: signedIn)
    }

    func canaries(_ rig: OfficeRig) -> Int {
        let scratch = rig.office.setup.paths.scratch.path
        return ((try? FileManager.default.contentsOfDirectory(atPath: scratch)) ?? [])
            .filter { $0.hasPrefix("canary-") }.count
    }

    /// The stand-in only knows its version, so the test starts by itself and fails.
    @Test func aFailureReachesTheOwnerOnceAndPausesWork() async throws {
        let rig = try office(asks: false)
        try await rig.office.launch()
        #expect(await rig.office.banners.first?.sentence.hasPrefix("HQ is testing Claude Code 9.9.9") == true)
        for _ in 0..<200 where await rig.office.selfTestNotice == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let notice = try #require(await rig.office.selfTestNotice)
        #expect(notice.text.contains("Claude Code 9.9.9 failed the self-test"))
        #expect(await rig.office.banners.map(\.code) == ["HQ-CANARY-004"])
        await rig.office.dismissSelfTestNotice()
        await rig.office.refresh()
        #expect(await rig.office.selfTestNotice == nil)
        #expect(await rig.office.selfTested == "9.9.9")
        #expect(canaries(rig) == 1, "one test per version")
        await rig.tearDown()
    }

    @Test func aPassIsSilent() async throws {
        let rig = try office(asks: false)
        let checks = CanaryCheck.Name.allCases.map { CanaryCheck($0, true, "") }
        try CanaryStore(paths: rig.office.setup.paths).save(
            CanaryReport(version: "9.9.9", ranAt: .distantPast, checks: checks))
        try await rig.office.launch()
        #expect(await rig.office.banners.isEmpty)
        #expect(await rig.office.pauseReason == nil)
        #expect(await rig.office.selfTestNotice == nil)
        #expect(canaries(rig) == 0)
        await rig.tearDown()
    }

    @Test func itWaitsForTheOwnerWhenAskedToAndForASignIn() async throws {
        for (asks, signedIn) in [(true, true), (false, false)] {
            let rig = try office(asks: asks, signedIn: signedIn)
            try await rig.office.launch()
            #expect(await rig.office.selfTested == nil)
            #expect(await rig.office.banners.map(\.code) == ["HQ-CANARY-006"])
            #expect(canaries(rig) == 0)
            await rig.tearDown()
        }
    }

    /// Trial finding 22: the Inbox said "Your team is working" while every task waited for the self-test.
    @Test func aPausedOfficeNeverSaysTheTeamIsWorking() {
        let now = Date(timeIntervalSince1970: 0)
        let reasons = [
            CLIReadiness.needsCanary(version: "9.9.9"), .failed(version: "9.9.9", checks: [.sandbox]), .missing,
        ]
        .compactMap { ReadinessProbe.banner($0, at: now)?.reason }
        #expect(
            reasons == [
                "Claude Code 9.9.9 is new to HQ", "Claude Code 9.9.9 failed the self-test (sandbox)",
                "HQ can't find Claude Code",
            ])
        let busy = OfficeSnapshot(working: 2, goals: 1)  // tasks keep "working" while they wait
        #expect(busy.statusLine(paused: reasons[0]) == "Work is paused: Claude Code 9.9.9 is new to HQ")
        #expect(
            busy.emptyInbox(paused: reasons[0])
                == "No approvals waiting. Work is paused: Claude Code 9.9.9 is new to HQ.")
        #expect(busy.emptyInbox(paused: nil) == "No approvals waiting. Your team is working.")
        #expect(OfficeSnapshot(goals: 1).emptyInbox(paused: nil) == "No approvals waiting. 1 goal under way.")
        #expect(OfficeSnapshot().emptyInbox(paused: nil) == "No approvals waiting. Office is quiet.")
    }
}

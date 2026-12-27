import Foundation
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator
@testable import HQRuntime

/// The quota reserve (CEO E8).
@Suite("Quota reserve")
struct ReserveTests {
    static let now = Date(timeIntervalSince1970: 1_782_400_000)
    static let reset = now.addingTimeInterval(3600)

    static func pause(_ reserve: QuotaReserve, used: Double?, warns: Bool = false, tokens: Int = 0, passed: Date? = nil)
        -> QuotaReserve.Pause?
    {
        let window = UsageWindow(used: used, isWarning: warns, until: reset)
        return reserve.pause(window: window, tokens: tokens, passed: passed, at: now)
    }

    @Test func onlyTheOwnersPartIsLeft() {
        #expect(Self.pause(.init(), used: 0.79) == nil && Self.pause(.init(), used: 0.8) != nil)
        #expect(Self.pause(.init(share: 0.5), used: 0.5) != nil)
        #expect(Self.pause(.init(), used: nil, warns: true) != nil, "the CLI's own warning")
        #expect(Self.pause(.init(isOn: false), used: 1, warns: true) == nil)
        #expect(Self.pause(.init(), used: 0.9, passed: Self.reset) == nil, "the owner said to go on")
        #expect(Self.pause(.init(), used: 0.9, passed: Self.now) != nil, "until the reset, no longer")
        #expect(Self.pause(.init(ceiling: 100), used: 0.1, tokens: 100) == .ceiling(100))
        #expect(Self.pause(.init(ceiling: 100), used: 0.1, tokens: 99) == nil)
        let old = UsageWindow(used: 0.9, isWarning: true, until: Self.now)
        #expect(QuotaReserve().pause(window: old, tokens: 0, passed: nil, at: Self.now) == nil, "it has reset")
    }

    /// A warning in a run's stream pauses new starts, a relaunch keeps the pause, and Work anyway ends it.
    @Test func aWarningPausesNewWorkUntilTheOwnerSaysGoOn() async throws {
        let rig = try OfficeRig(), office = rig.office
        #expect(await office.banners.isEmpty)
        let reset = office.store.now().addingTimeInterval(7200)
        try office.router.observe(
            RateLimit(status: "allowed_warning", resetsAt: reset, kind: "five_hour", utilization: 0.83))
        await office.checkReserve()
        let banner = try #require(await office.banners.first)
        #expect(banner.code == "HQ-USAGE-001" && banner.isCalm && !banner.informational)
        #expect(banner.sentence.contains("83%") && banner.fix == .workAnyway)
        #expect(await office.pauseReason != nil)
        #expect(await office.orchestrator.startsPausedReason != nil)

        var again = office.setup
        again.claudeOverride = nil
        let second = try Office(again)
        await second.checkReserve()
        #expect(await second.banners.map(\.code) == ["HQ-USAGE-001"], "a relaunch keeps it")
        await second.shutDown()

        try await office.workAnyway()
        #expect(await office.banners.isEmpty)
        #expect(await office.orchestrator.startsPausedReason == nil)
        await rig.tearDown()
    }

    @Test func aCeilingCountsTheLastFiveHours() async throws {
        let rig = try OfficeRig(), store = rig.office.store, now = store.now()
        try store.write { db in
            for (hours, tokens) in [(6.0, 900), (4.0, 300), (1.0, 250)] {
                var usage = UsageRecord(
                    timestamp: now.addingTimeInterval(-hours * 3600), goalId: "g", sessionId: nil, inputTokens: tokens,
                    outputTokens: 0, cacheWriteTokens: 0, cacheReadTokens: 0, toolCalls: 0)
                try usage.insert(db)
            }
        }
        #expect(try rig.office.recentTokens() == 550)
        try await rig.office.setReserve(QuotaReserve(ceiling: 600))
        #expect(await rig.office.banners.isEmpty)
        try await rig.office.setReserve(QuotaReserve(ceiling: 500))
        #expect(await rig.office.reservePause == .ceiling(550))
        try await rig.office.setReserve(QuotaReserve(isOn: false, ceiling: 500))
        #expect(await rig.office.banners.isEmpty)
        await rig.tearDown()
    }
}

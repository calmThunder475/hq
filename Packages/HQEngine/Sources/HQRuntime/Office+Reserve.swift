import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// The quota reserve (CEO E8): new work waits while only the owner's part of the usage is left; running work carries on.
extension Office {
    static let reserveKey = "usage.reserve", passedKey = "usage.reserve.passed"
    static let reserveCode = "HQ-USAGE-001"

    nonisolated public var reserve: QuotaReserve {
        (try? store.setting(QuotaReserve.self, Self.reserveKey)) ?? QuotaReserve()
    }

    public func setReserve(_ reserve: QuotaReserve) async throws {
        try store.setSetting(reserve, Self.reserveKey)
        await checkReserve()
    }

    /// The owner lets HQ use their part, until the window that is nearly spent resets.
    public func workAnyway() async throws {
        let now = store.now()
        var until = now.addingTimeInterval(TimeInterval(QuotaReserve.hours * 3600))
        if case .window(let window) = reservePause { until = window.until }
        try store.setSetting(until, Self.passedKey)
        await checkReserve()
    }

    nonisolated public var usageWindow: UsageWindow? {
        let window = (try? store.setting(UsageWindow.self, ModelRouter.windowKey)) ?? nil
        return window.flatMap { $0.until > store.now() ? $0 : nil }
    }

    nonisolated public func recentTokens() throws -> Int {
        let since = store.now().addingTimeInterval(-TimeInterval(QuotaReserve.hours * 3600))
        return try store.read { db in
            try Int.fetchOne(
                db,
                sql: """
                    SELECT SUM(u.input_tokens + u.output_tokens + u.cache_write_tokens + u.cache_read_tokens)
                    FROM usage u LEFT JOIN sessions s ON s.id = u.session_id
                    WHERE u.timestamp >= ? AND COALESCE(s.brain, 'claude-code') = 'claude-code'
                    """, arguments: [since]) ?? 0
        }
    }

    /// Cheap enough for every look at the office: pauses or lets go only when something changed.
    public func checkReserve() async {
        let next = currentReservePause()
        guard next != reservePause else { return }
        reservePause = next
        await settlePause()
    }

    func currentReservePause() -> QuotaReserve.Pause? {
        let reserve = reserve
        guard reserve.isOn else { return nil }
        let passed = (try? store.setting(Date.self, Self.passedKey)) ?? nil
        let tokens = reserve.ceiling == nil ? 0 : (try? recentTokens()) ?? 0
        return reserve.pause(window: usageWindow, tokens: tokens, passed: passed, at: store.now())
    }

    var reserveBanner: Banner? {
        guard let reservePause else { return nil }
        let sentence =
            switch reservePause {
            case .window(let window):
                "HQ keeps the rest of your Claude usage for you. "
                    + (window.used.map { "\($0.formatted(.percent.precision(.fractionLength(0)))) is used. " } ?? "")
                    + "New work starts again \(Self.moment(window.until, now: store.now())). Running work carries on."
            case .ceiling:
                "HQ has used its share of tokens for now. New work starts again when fewer were used in the last "
                    + "\(QuotaReserve.hours) hours. Running work carries on."
            }
        if othersGoOn {
            var banner = Banner(
                code: Self.reserveCode,
                sentence:
                    "HQ keeps the rest of your Claude usage for you. New work goes on with your other brains; what "
                    + "needs Claude Code waits.", checkedAt: store.now(), fix: .workAnyway)
            banner.informational = true
            return banner
        }
        var banner = Banner(code: Self.reserveCode, sentence: sentence, checkedAt: store.now(), fix: .workAnyway)
        banner.isCalm = true
        return banner
    }

    /// "at 4:00 PM", or "on Sunday at 4:00 PM" when that is another day.
    static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = "at \(date.formatted(date: .omitted, time: .shortened))"
        return calendar.isDate(date, inSameDayAs: now)
            ? time : "on \(date.formatted(.dateTime.weekday(.wide).day().month(.wide))) \(time)"
    }
}

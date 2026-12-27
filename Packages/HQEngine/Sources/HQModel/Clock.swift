import Foundation

/// Every sleep, timeout, backoff and watchdog in HQEngine goes through this, so tests run in fake time. A
/// SwiftLint rule bans `Task.sleep` and `Date()` elsewhere in the engine.
public protocol EngineClock: Sendable {
    func now() -> Date
    /// Suspends until `deadline` (or returns at once if it has passed). Throws `CancellationError` when cancelled.
    func sleep(until deadline: Date) async throws
}

extension EngineClock {
    public func sleep(for duration: Duration) async throws {
        try await sleep(until: now().addingTimeInterval(duration.timeInterval))
    }
}

/// The real clock.
public struct SystemClock: EngineClock {
    public init() {}

    public func now() -> Date { Date() }

    public func sleep(until deadline: Date) async throws {
        let seconds = deadline.timeIntervalSinceNow
        if seconds > 0 { try await Task.sleep(for: .seconds(seconds)) } else { try Task.checkCancellation() }
    }
}

extension Duration {
    public var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

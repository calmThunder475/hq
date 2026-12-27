import Foundation
import HQModel
import Synchronization

/// Virtual time that never waits: `sleep(until:)` moves `now` forward to the deadline and returns. End-to-end
/// engine tests use it so a whole goal runs in milliseconds with the same timestamps every time.
public final class ImmediateClock: EngineClock {
    private let current: Mutex<Date>
    /// Runs on every sleep, before time moves: a test can change state "while" something sleeps.
    public let onSleep = Mutex<(@Sendable (Date) -> Void)?>(nil)

    public init(start: Date = Date(timeIntervalSince1970: 1_800_000_000)) { current = Mutex(start) }

    public func now() -> Date { current.withLock { $0 } }

    public func sleep(until deadline: Date) async throws {
        try Task.checkCancellation()
        onSleep.withLock { $0 }?(deadline)
        current.withLock { $0 = max($0, deadline) }
        await Task.yield()
        try Task.checkCancellation()
    }
}

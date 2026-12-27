import Foundation

/// The owner's own Claude use comes first (CEO E8): HQ starts nothing new once only the owner's part is left.
public struct QuotaReserve: Sendable, Equatable, Codable {
    public static let shares = stride(from: 0.05, through: 0.5, by: 0.05).map { ($0 * 100).rounded() / 100 }
    public static let hours = 5

    public var isOn = true
    /// The part of a usage window that stays the owner's.
    public var share = 0.2
    /// The most tokens HQ may use in any 5 hours; nil means no ceiling of its own.
    public var ceiling: Int?

    public init(isOn: Bool = true, share: Double = 0.2, ceiling: Int? = nil) {
        (self.isOn, self.share, self.ceiling) = (isOn, share, ceiling)
    }

    /// Why new work waits, if it does.
    public enum Pause: Sendable, Equatable {
        case window(UsageWindow)
        case ceiling(Int)
    }

    /// `tokens` is what HQ used in the last 5 hours; `passed` is until when the owner said to go on anyway.
    public func pause(window: UsageWindow?, tokens: Int, passed: Date?, at now: Date) -> Pause? {
        if !isOn || (passed ?? .distantPast) > now { return nil }
        if let window, window.until > now, window.isWarning || (window.used ?? 0) >= 1 - share - 0.0001 {
            return .window(window)
        }
        return ceiling.flatMap { tokens >= $0 ? .ceiling(tokens) : nil }
    }
}

/// What the CLI last said about the owner's usage window.
public struct UsageWindow: Sendable, Equatable, Codable {
    /// 0 to 1, when the CLI says.
    public var used: Double?
    /// The CLI itself warned, or the limit is reached.
    public var isWarning: Bool
    public var until: Date

    public init(used: Double?, isWarning: Bool, until: Date) {
        (self.used, self.isWarning, self.until) = (used, isWarning, until)
    }
}

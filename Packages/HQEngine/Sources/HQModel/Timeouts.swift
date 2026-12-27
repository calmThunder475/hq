import Foundation

/// Every duration HQ waits for, in one value. Tests pass a scaled copy; production uses `.standard`. The numbers
/// come from the plan and the approval contract.
public struct Timeouts: Sendable, Equatable, Codable {
    /// How long `/decide` holds a call waiting for the owner before deny-and-end.
    public var decideHold: Duration = .seconds(30)
    /// `hq-hook`'s connect and read timeouts; both deny when they expire.
    public var hookConnect: Duration = .seconds(2)
    public var hookRead: Duration = .seconds(45)
    /// The PreToolUse hook timeout written into the per-run settings (above both of the above).
    public var hookSetting: Duration = .seconds(60)
    /// The SessionStart handshake must arrive within this.
    public var handshake: Duration = .seconds(10)
    /// SIGINT, then SIGTERM after this grace period, for ending a blocked session.
    public var stopGrace: Duration = .seconds(10)
    /// `killpg` grace for Stop, orphan cleanup and Emergency stop.
    public var processGroupGrace: Duration = .seconds(5)
    /// Pause lets the current tool call finish for up to this long.
    public var pauseToolGrace: Duration = .seconds(60)
    /// A single-use grant expires after this.
    public var grantExpiry: Duration = .seconds(30 * 60)
    /// Retry backoff when a usage-limit reset time is unknown; after the last, an Inbox card.
    public var limitRetryBackoff: [Duration] = [.seconds(15 * 60), .seconds(30 * 60), .seconds(60 * 60)]
    public var limitRetryCardAfter: Int = 4
    /// Probing for a successful database write after a failure: first interval, then the cap.
    public var databaseProbeFirst: Duration = .seconds(30)
    public var databaseProbeMax: Duration = .seconds(5 * 60)
    /// A planning run that sends nothing for this long is stopped and becomes a card (trial finding 15).
    public var planSilence: Duration = .seconds(5 * 60)
    /// UI observation throttle.
    public var observationThrottle: Duration = .milliseconds(200)
    /// The workload check (hiring by workload, M6).
    public var hiringTick: Duration = .seconds(3 * 60)

    public init() {}

    public static let standard = Timeouts()

    /// Every duration multiplied by `factor`, for fast tests.
    public func scaled(by factor: Double) -> Timeouts {
        func scale(_ value: Duration) -> Duration { .seconds(value.timeInterval * factor) }
        var copy = self
        copy.decideHold = scale(decideHold)
        copy.hookConnect = scale(hookConnect)
        copy.hookRead = scale(hookRead)
        copy.hookSetting = scale(hookSetting)
        copy.handshake = scale(handshake)
        copy.stopGrace = scale(stopGrace)
        copy.processGroupGrace = scale(processGroupGrace)
        copy.pauseToolGrace = scale(pauseToolGrace)
        copy.grantExpiry = scale(grantExpiry)
        copy.planSilence = scale(planSilence)
        copy.limitRetryBackoff = limitRetryBackoff.map(scale)
        copy.databaseProbeFirst = scale(databaseProbeFirst)
        copy.databaseProbeMax = scale(databaseProbeMax)
        copy.observationThrottle = scale(observationThrottle)
        copy.hiringTick = scale(hiringTick)
        return copy
    }
}

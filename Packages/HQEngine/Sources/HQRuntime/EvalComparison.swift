import Foundation

/// The router's proof (owner change 7, DoD 3): the same goals once with the router and once with everything on
/// Large. Preparing and scoring are here; running it needs the owner's yes, because it costs about two full evals.
public struct EvalComparison: Sendable, Equatable, Codable {
    /// The router may pass at most this many percentage points fewer goals than all-Large.
    public static let allowedGap = 5.0
    /// And has to use at least this much less.
    public static let neededSaving = 0.4
    /// Tokens an agent run used on average in the live goals of 2026-12-23 (cache reads included).
    public static let tokensPerRun = 75_000

    public var router: [EvalScore]
    public var allLarge: [EvalScore]

    public init(router: [EvalScore], allLarge: [EvalScore]) {
        self.router = router
        self.allLarge = allLarge
    }

    static func passRate(_ scores: [EvalScore]) -> Double {
        scores.isEmpty ? 0 : 100 * Double(scores.filter(\.passed).count) / Double(scores.count)
    }

    static func units(_ scores: [EvalScore]) -> Double { scores.map(\.units).reduce(0, +) }

    /// Points the router is behind all-Large (negative when it's ahead).
    public var gap: Double { Self.passRate(allLarge) - Self.passRate(router) }

    /// 0 to 1, in usage weighted by model size.
    public var saving: Double {
        let large = Self.units(allLarge)
        return large > 0 ? 1 - Self.units(router) / large : 0
    }

    /// Both halves ran the same goals.
    public var isComplete: Bool { !router.isEmpty && Set(router.map(\.goal)) == Set(allLarge.map(\.goal)) }

    public var passed: Bool { isComplete && gap <= Self.allowedGap && saving >= Self.neededSaving }

    public func summary(date: String) -> String {
        func row(_ name: String, _ scores: [EvalScore]) -> String {
            "| \(name) | \(scores.filter(\.passed).count) of \(scores.count) | "
                + "\(scores.map(\.tokens).reduce(0, +)) | \(Int(Self.units(scores))) |"
        }
        let percent = Int((saving * 100).rounded())
        let behind = String(format: "%.1f", max(gap, 0))
        return """
            # Router against all-Large, \(date)

            | | Passed | Tokens | Usage weighted by model size |
            |---|---|---|---|
            \(row("Router", router))
            \(row("All on Large", allLarge))

            The router is \(behind) points behind (at most \(Int(Self.allowedGap)) allowed) and uses \(percent)% \
            less (at least \(Int(Self.neededSaving * 100))% needed): \
            **\(passed ? "passed" : "not passed")**. The weights are estimates from Claude's public prices.

            """
    }

    /// What the owner is told, and asked, before any quota is used.
    public static func quotaNote(_ goals: [EvalGoal]) -> String {
        let runs = 2 * goals.map(\.expectedRuns).reduce(0, +)
        let tokens = Double(runs * tokensPerRun) / 1_000_000
        return """
            This runs \(goals.count) goals twice on your Claude subscription, once with the router and once with \
            everything on Large: \(2 * goals.count) goal runs, about \(runs) agent runs and roughly \
            \(Int(tokens.rounded())) million tokens, most of them cache reads. HQ can't say \
            what share of your usage windows that is; it may well sleep through a window's reset. It uses your plan's \
            quota (no money, no API key), and every goal \
            works only in HQ's scratch folders.
            """
    }
}

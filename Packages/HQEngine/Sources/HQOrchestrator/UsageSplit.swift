import Foundation
import GRDB
import HQModel
import HQStore

/// One tier's share of a goal's usage.
public struct TierUsage: Sendable, Equatable, Codable {
    public var tier: ModelTier
    public var runs: Int
    public var tokens: Int
    /// `UsageUnits.large`: what these tokens would weigh on Large.
    public var units: Double

    public init(tier: ModelTier, runs: Int, tokens: Int, units: Double) {
        self.tier = tier
        self.runs = runs
        self.tokens = tokens
        self.units = units
    }

    /// What they weigh on their own tier.
    public var weighted: Double { units * (UsageUnits.tiers[tier] ?? 1) }
}

/// Usage by tier, and the estimated saving against running the same work on Large only.
public struct UsageSplit: Sendable, Equatable, Codable {
    public var tiers: [TierUsage]

    public init(tiers: [TierUsage]) { self.tiers = tiers }

    public var weighted: Double { tiers.map(\.weighted).reduce(0, +) }

    /// 0 to 1. An estimate: it assumes Large would have used the same tokens.
    public var saving: Double {
        let large = tiers.map(\.units).reduce(0, +)
        return large > 0 ? 1 - weighted / large : 0
    }

    /// "Small 2 runs, 30,100 tokens · Large 1 run, 12,000 tokens. About 34% less than all on Large (estimate)."
    public var line: String {
        let parts = tiers.sorted { $0.tier < $1.tier }.map {
            "\($0.tier.name) \($0.runs) \($0.runs == 1 ? "run" : "runs"), \($0.tokens.formatted()) tokens"
        }
        let percent = Int((saving * 100).rounded())
        return parts.joined(separator: " · ") + ". About \(percent)% less than all on Large (estimate)."
    }
}

/// The runs of one task that went to Large for one reason.
public struct LargeWork: Sendable, Equatable, Codable {
    public var task: String
    public var title: String
    public var reason: String
    public var runs: Int
    public var tokens: Int

    /// "t3, Write the draft: 2 runs, 41,000 tokens. Moved up: it failed QA twice."
    public var line: String {
        let name = title.isEmpty ? "The CEO's plan" : "\(task), \(title)"
        let why = reason.prefix(1).uppercased() + reason.dropFirst()
        return "\(name): \(runs) \(runs == 1 ? "run" : "runs"), \(tokens.formatted()) tokens. \(why)."
    }
}

extension HQStore {
    /// What ran on Large in a goal, the heaviest first.
    public func largeWork(goal: String) throws -> [LargeWork] {
        try read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT s.task_id AS task, COALESCE(t.title, '') AS title,
                      json_extract(s.route_json, '$.reason') AS reason, COUNT(DISTINCT s.id) AS runs,
                      COALESCE(SUM(u.input_tokens + u.output_tokens + u.cache_write_tokens + u.cache_read_tokens), 0)
                        AS tokens
                    FROM sessions s LEFT JOIN usage u ON u.session_id = s.id
                      LEFT JOIN tasks t ON t.goal_id = s.goal_id AND t.id = s.task_id
                    WHERE s.goal_id = ? AND json_extract(s.route_json, '$.tier') = 'large'
                    GROUP BY 1, 2, 3 ORDER BY tokens DESC, task
                    """, arguments: [goal]
            ).map {
                LargeWork(
                    task: $0["task"], title: $0["title"], reason: $0["reason"] ?? "", runs: $0["runs"],
                    tokens: $0["tokens"])
            }
        }
    }

    /// Usage by tier of one goal's routed runs; nil when none was routed.
    public func usageSplit(goal: String) throws -> UsageSplit? {
        let tiers = try read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT json_extract(s.route_json, '$.tier') AS tier, COUNT(*) AS runs,
                      SUM(u.input_tokens) AS input, SUM(u.output_tokens) AS output,
                      SUM(u.cache_write_tokens) AS writes, SUM(u.cache_read_tokens) AS reads
                    FROM usage u JOIN sessions s ON s.id = u.session_id
                    WHERE u.goal_id = ? AND s.route_json IS NOT NULL GROUP BY 1
                    """, arguments: [goal]
            ).compactMap { row -> TierUsage? in
                guard let tier = ModelTier(rawValue: row["tier"] ?? "") else { return nil }
                let input: Int = row["input"]
                let output: Int = row["output"]
                let writes: Int = row["writes"]
                let reads: Int = row["reads"]
                return TierUsage(
                    tier: tier, runs: row["runs"], tokens: input + output + writes + reads,
                    units: UsageUnits.large(input: input, output: output, cacheWrite: writes, cacheRead: reads))
            }
        }
        return tiers.isEmpty ? nil : UsageSplit(tiers: tiers.sorted { $0.tier < $1.tier })
    }
}

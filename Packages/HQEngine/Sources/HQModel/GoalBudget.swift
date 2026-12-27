import Foundation

/// The most one goal may use, when the owner set a limit (gate 1, Q9). Each limit works by itself; nil means none.
public struct GoalBudget: Sendable, Equatable, Codable {
    public var toolCalls: Int?
    /// Counted as on the Usage page: tokens from the cache are in it.
    public var tokens: Int?

    public init(toolCalls: Int? = nil, tokens: Int? = nil) {
        self.toolCalls = toolCalls.flatMap { $0 > 0 ? $0 : nil }
        self.tokens = tokens.flatMap { $0 > 0 ? $0 : nil }
    }

    public var isSet: Bool { toolCalls != nil || tokens != nil }

    public func isExceeded(by used: GoalUse) -> Bool {
        toolCalls.map { used.toolCalls > $0 } ?? false || tokens.map { used.tokens > $0 } ?? false
    }

    /// A limit that is used up, or nearly, is doubled until there is room again; the other one stays.
    public func raised(past used: GoalUse) -> GoalBudget {
        func room(_ limit: Int?, _ used: Int) -> Int? {
            guard var limit, limit > 0 else { return nil }
            while used >= limit { limit *= 2 }
            return limit
        }
        return GoalBudget(toolCalls: room(toolCalls, used.toolCalls), tokens: room(tokens, used.tokens))
    }

    /// "300 tool calls and 2,000,000 tokens".
    public var words: String {
        [toolCalls.map { "\($0.formatted()) tool calls" }, tokens.map { "\($0.formatted()) tokens" }]
            .compactMap { $0 }.joined(separator: " and ")
    }
}

/// What a goal used so far.
public struct GoalUse: Sendable, Equatable {
    public var toolCalls: Int
    public var tokens: Int
    /// A run's safety hooks failed, so some of its tool calls may be missing.
    public var isIncomplete: Bool

    public init(toolCalls: Int = 0, tokens: Int = 0, isIncomplete: Bool = false) {
        self.toolCalls = toolCalls
        self.tokens = tokens
        self.isIncomplete = isIncomplete
    }

    /// "120 of 300 tool calls · 450,000 of 2,000,000 tokens": only what has a limit.
    public func line(of budget: GoalBudget) -> String {
        let parts = [
            budget.toolCalls.map { "\(toolCalls.formatted()) of \($0.formatted()) tool calls" },
            budget.tokens.map { "\(tokens.formatted()) of \($0.formatted()) tokens" },
        ]
        return parts.compactMap { $0 }.joined(separator: " · ")
            + (isIncomplete ? " (maybe more: a run's count is incomplete)" : "")
    }
}

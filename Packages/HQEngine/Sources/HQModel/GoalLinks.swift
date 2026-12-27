import Foundation

/// Goals that build on other goals (trial finding 28).
public enum GoalLinks {
    /// What a plan says when its goal needs no other goal's work.
    public static let none = "none"

    private static let names = [
        "\\bgoals? *(#|no\\.? *|number *)?\\d+\\b",
        "\\b(after|from|on|in|of|with) (the |my |our |that |an? )?(earlier|previous|last|first|other) goal\\b",
    ]

    /// "Run this after goal 1", "the website from the last goal".
    public static func namesAGoal(_ text: String) -> Bool {
        names.contains { text.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    private static let small: Set<String> = [
        "that", "this", "with", "from", "have", "will", "would", "your", "into", "when", "then", "them", "they",
        "there", "what", "which", "goal", "goals", "task", "tasks", "want", "should", "could", "make", "after",
    ]

    /// The words that say what a text is about, cut to a stem so "closed" and "close" are one.
    public static func topics(_ text: String) -> Set<String> {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(words.filter { $0.count >= 4 && !small.contains($0) }.map { String($0.prefix(5)) })
    }

    /// Two texts that say the same thing in other words.
    public static func isSame(_ one: String, _ other: String) -> Bool {
        let first = topics(one), second = topics(other)
        guard let least = [first.count, second.count].min(), least > 0 else { return false }
        return Double(first.intersection(second).count) >= 0.4 * Double(least)
    }
}

extension PlanValidator {
    static func goalIssues(_ plan: Plan, context: PlanContext) -> [ValidationIssue] {
        guard let goals = context.otherGoals, !goals.isEmpty else { return [] }
        let example = "one of \(goals.sorted().prefix(10).joined(separator: ", ")), or \"none\""
        guard let after = plan.afterGoal else {
            guard context.namesAGoal else { return [] }
            return [
                ValidationIssue(
                    path: "after_goal", value: "missing",
                    rule: "this goal names another goal, so say whether it needs that goal's work", example: example)
            ]
        }
        guard after != GoalLinks.none, !goals.contains(after) else { return [] }
        return [ValidationIssue(path: "after_goal", value: "\"\(after)\"", rule: "no such goal", example: example)]
    }
}

import Foundation

/// What the CEO's planning turn produced, before validation.
///
/// A refusal or an empty reply goes straight to a problem card; malformed JSON goes to the repair loop
/// (plan, "Failure handling").
public enum PlanReply: Sendable, Equatable {
    case empty
    /// The reply has no JSON object at all, for example "I can't help with that."
    case refusal(text: String)
    /// Something JSON-shaped that doesn't parse.
    case malformed(text: String)
    case json(Data)

    public static func classify(_ text: String) -> PlanReply {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        guard let candidate = jsonCandidate(in: trimmed) else { return .refusal(text: trimmed) }
        let data = Data(candidate.utf8)
        guard case .object? = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return .malformed(text: candidate)
        }
        return .json(data)
    }

    /// The first fenced ```json block, else the text from the first `{` to the last `}`.
    static func jsonCandidate(in text: String) -> String? {
        if let fence = text.range(of: "```json") ?? text.range(of: "```JSON") {
            let rest = text[fence.upperBound...]
            if let close = rest.range(of: "```") {
                return String(rest[..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close else {
            return nil
        }
        return String(text[open...close])
    }
}

/// The repair loop's re-ask and the owner's problem card share one rendering of the issues.
public enum PlanRepair {
    public static let maxReasks = 2
    /// Planning runs before the owner hears, counted across relaunches.
    public static let maxRuns = maxReasks + 1

    public static func reaskChange(_ issues: [ValidationIssue]) -> String {
        "Your change didn't validate. Fix every problem below and reply with the whole hq-replan block again.\n"
            + issues.map { "- \($0)" }.joined(separator: "\n")
    }

    public static func reask(_ issues: [ValidationIssue]) -> String {
        "Your plan didn't validate. Fix every problem below and reply with the whole plan as one JSON object.\n"
            + issues.map { "- \($0)" }.joined(separator: "\n")
    }
}

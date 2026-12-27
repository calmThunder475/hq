import Foundation
import HQAdapters
import HQModel

/// The CEO's ```hq-ruling block on a change training proposed.
public struct HQRuling: Sendable, Equatable, Decodable {
    public var approve: Bool
    public var why: String
    /// What settles it; without one the owner decides.
    public var rule: String?

    public init(approve: Bool, why: String, rule: String?) {
        self.approve = approve
        self.why = why
        self.rule = rule
    }

    static func find(in text: String) -> HQRuling? {
        FencedBlock.bodies("hq-ruling", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(HQRuling.self, from: Data($0.utf8))
        }.first
    }
}

/// Whose call a change to a role card or the handbook is (plan part 14).
public enum TrainingJudge {
    /// The handbook's guardrails. Their words are always the owner's.
    static let guardrails = ["The owner", "Nothing leaves the office"]

    public static func topic(before: String, after: String, handbook: String?) -> DecisionTopic {
        if OptionScreen.proposesWidening(after) { return .permissions }
        if let handbook, isGuardrail(before, handbook) { return .rules }
        let both = before + "\n" + after
        let words = "\\b(permissions?|allowed|approvals?|network|web access)\\b"
        let about = both.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil
        return about || OwnerTopics.find(in: both) != nil ? .trainingRules : .trainingWording
    }

    private static func isGuardrail(_ words: String, _ handbook: String) -> Bool {
        if guardrails.contains(where: { words.contains("## " + $0) }) { return true }
        guard let place = handbook.range(of: words), !words.isEmpty else { return false }
        let heading = handbook[..<place.lowerBound].components(separatedBy: "\n").last { $0.hasPrefix("## ") }
        return heading.map { guardrails.contains(String($0.dropFirst(3))) } ?? false
    }
}

extension Prompts {
    static func judge(_ change: String, role: String, handbook: String) -> String {
        """
        You are HQ's CEO. After last night's training, the \(role.replacingOccurrences(of: "-", with: " ")) \
        proposes this change to their role card or the handbook:

        \(change)

        The handbook as it is:

        \(handbook)

        Approve it when it makes the work better, says something new and fits the handbook. Turn it down when it \
        repeats a rule, is only true for one task, or makes a rule weaker. Name what settles it. When you can't, leave \
        "rule" empty and the owner decides.

        End with one fenced block:

        ```hq-ruling
        {"approve": true, "why": "one sentence", "rule": "what in the handbook, card or owner's answers settles it"}
        ```
        """
    }
}

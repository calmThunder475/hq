import Foundation
import HQAdapters
import HQModel

/// A decision meeting's prompts (owner changes b, part 8). Positions start from the brief alone; the transcript is
/// shown only from round 1, so independence is in the structure, not a request.
extension Prompts {
    static func meetingBrief(question: String, from role: String, task: PlanTask, goal: String, roles: [String])
        -> String
    {
        """
        You are HQ's CEO, calling a decision meeting. The \(role) working on "\(task.title)" raised a choice:
        \(question)

        Goal: \(goal)
        Staff who could attend: \(roles.filter { $0 != "ceo" }.joined(separator: ", ")).

        Write the brief: the question, the constraints, the facts you know (from the goal and the code in this \
        folder), the options worth weighing, and 2 to 5 attendees whose roles know this best (include the \(role)).
        End with one fenced ```hq-brief block: {"question": "...", "constraints": "...", "facts": "...", \
        "options": [{"label": "A", "detail": "..."}], "attendees": ["role", ...]}.
        """
    }

    static func position(_ brief: MeetingBrief, role: String) -> String {
        """
        You're in a decision meeting as the \(role). Write your own position on this question, from the brief alone.

        \(brief.text)

        Give your recommendation (one option's label, or a new option), its pros, cons and risks, and the cost and \
        effort you expect. Cite a source for any fact you rely on. Don't change any files.
        """
    }

    static func meetingRound(_ brief: MeetingBrief, role: String, round: Int, transcript: String) -> String {
        """
        You're in a decision meeting as the \(role). This is discussion round \(round).

        \(brief.text)

        What's been said so far:
        \(transcript)

        Reply to the others: challenge facts (with sources), answer any question the owner added, and say whether \
        you've changed your mind and why. Keep it short. Don't change any files.
        End with one fenced ```hq-round block: {"option": "the label you now support", "changed": true or false}.
        """
    }

    static func decisionCard(_ brief: MeetingBrief, transcript: String) -> String {
        """
        You are HQ's CEO. Close the decision meeting and decide. Work from the goal, the handbook and the owner's \
        earlier answers, and name in "rule" which of them settles it. The owner gets your card instead when it's about \
        \(ownersCalls); when the options differ a lot in cost, time or result ("differ": true); or when you can't name \
        what settles it (leave "rule" empty).

        \(brief.text)

        The meeting:
        \(transcript)

        End with one fenced ```hq-decision block: {"summary": "the question in one sentence", "options": \
        [{"label": "A", "detail": "what it means, who supports it and why"}], "disagreements": "what's still \
        disputed", "recommended": "the label you choose", "why": "one sentence", "rule": "what settles it", \
        "differ": true or false}.
        """
    }
}

/// The CEO's ```hq-brief block, with the attendees HQ will call.
struct MeetingBrief: Codable, Equatable {
    var question: String
    var constraints: String?
    var facts: String?
    var options: [HQQuestion.Option]?
    var attendees: [String]

    var text: String {
        var lines = ["Question: \(question)"]
        if let constraints, !constraints.isEmpty { lines.append("Constraints: \(constraints)") }
        if let facts, !facts.isEmpty { lines.append("Known facts: \(facts)") }
        for option in options ?? [] { lines.append("Option \(option.label): \(option.detail ?? "")") }
        return lines.joined(separator: "\n")
    }

    static func find(in text: String) -> MeetingBrief? {
        FencedBlock.bodies("hq-brief", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(MeetingBrief.self, from: Data($0.utf8))
        }.first
    }
}

/// An attendee's ```hq-round block.
struct RoundBlock: Decodable, Equatable {
    var option: String?
    var changed: Bool?

    static func find(in text: String) -> RoundBlock? {
        FencedBlock.bodies("hq-round", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(RoundBlock.self, from: Data($0.utf8))
        }.first
    }
}

/// The CEO's ```hq-decision block: its choice, or its recommendation when the owner decides.
struct DecisionCard: Decodable, Equatable {
    var summary: String?
    var options: [HQQuestion.Option]
    var disagreements: String?
    var recommended: String?
    var why: String?
    var rule: String?
    /// The options differ a lot in cost, time or result.
    var differ: Bool?

    static func find(in text: String) -> DecisionCard? {
        FencedBlock.bodies("hq-decision", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(DecisionCard.self, from: Data($0.utf8))
        }.first
    }
}

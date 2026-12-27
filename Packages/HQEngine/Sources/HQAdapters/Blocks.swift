import Foundation

/// Fenced JSON blocks an agent ends its turn with: ```hq-question, ```hq-verdict (and in M4 hq-lessons,
/// hq-proposal). HQ reads them from the final assistant text; agents never write HQ's own files.
public enum FencedBlock {
    /// The bodies of every ```name block, in order.
    public static func bodies(_ name: String, in text: String) -> [String] {
        var bodies: [String] = []
        var current: [Substring]?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if current == nil, trimmed == "```\(name)" {
                current = []
            } else if current != nil, trimmed == "```" {
                bodies.append((current ?? []).joined(separator: "\n"))
                current = nil
            } else if current != nil {
                current?.append(line)
            }
        }
        return bodies
    }
}

/// The `hq-question` block (eng review S5).
public struct HQQuestion: Sendable, Equatable, Codable {
    public struct Option: Sendable, Equatable, Codable {
        public var label: String
        public var detail: String?

        public init(label: String, detail: String? = nil) {
            self.label = label
            self.detail = detail
        }
    }

    public var question: String
    public var options: [Option]
    public var recommended: String?
    public var kind: String?

    public init(question: String, options: [Option] = [], recommended: String? = nil, kind: String? = nil) {
        self.question = question
        self.options = options
        self.recommended = recommended
        self.kind = kind
    }
}

/// How a finished turn asks for the owner, if it does.
public enum QuestionOutcome: Sendable, Equatable {
    case question(HQQuestion)
    /// No block, but the closing text asks for a decision: a card showing the text verbatim (run 9).
    case prose(String)
    /// A block that didn't parse: the same card plus a note.
    case invalid(text: String, note: String)
}

public enum QuestionDetector {
    static let decisionPhrases = [
        "decision needed", "please choose", "please confirm", "please pick", "which option", "which approach",
        "needs_context", "let me know which",
    ]

    /// Reads the final assistant text of a turn. The orchestrator applies it only when the task isn't finished.
    public static func detect(_ text: String) -> QuestionOutcome? {
        if let body = FencedBlock.bodies("hq-question", in: text).last {
            do {
                let question = try JSONDecoder().decode(HQQuestion.self, from: Data(body.utf8))
                guard !question.question.isEmpty else {
                    return .invalid(text: text, note: "the hq-question block has an empty question")
                }
                return .question(question)
            } catch {
                return .invalid(text: text, note: "the hq-question block isn't valid JSON: \(error)")
            }
        }
        let paragraphs = text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let closing = paragraphs.suffix(3).joined(separator: "\n").lowercased()
        if closing.contains("?") || decisionPhrases.contains(where: closing.contains) { return .prose(text) }
        return nil
    }
}

/// The `hq-verdict` block a Tech-lead review or QA run ends with.
public struct HQVerdict: Sendable, Equatable, Codable {
    public enum Value: String, Sendable, Codable { case pass, fail }

    public var verdict: Value
    public var notes: String

    public init(verdict: Value, notes: String) {
        self.verdict = verdict
        self.notes = notes
    }

    /// The last valid verdict block, or nil (a missing verdict counts as a fail with a note, in the orchestrator).
    public static func find(in text: String) -> HQVerdict? {
        FencedBlock.bodies("hq-verdict", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(HQVerdict.self, from: Data($0.utf8))
        }.first
    }
}

/// The `hq-lessons` block an employee may end a task with: lessons for its own notes and for the workspace's.
public struct HQLessons: Sendable, Equatable, Codable {
    public var mine: [String]
    public var workspace: [String]

    public init(mine: [String] = [], workspace: [String] = []) {
        self.mine = mine
        self.workspace = workspace
    }

    enum CodingKeys: String, CodingKey { case mine, workspace }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mine = try values.decodeIfPresent([String].self, forKey: .mine) ?? []
        workspace = try values.decodeIfPresent([String].self, forKey: .workspace) ?? []
    }

    /// Every valid block's lessons, merged.
    public static func find(in text: String) -> HQLessons? {
        let blocks = FencedBlock.bodies("hq-lessons", in: text).compactMap {
            try? JSONDecoder().decode(HQLessons.self, from: Data($0.utf8))
        }
        guard !blocks.isEmpty else { return nil }
        return HQLessons(mine: blocks.flatMap(\.mine), workspace: blocks.flatMap(\.workspace))
    }
}

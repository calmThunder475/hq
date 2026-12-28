import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// A card in the owner's Inbox: an agent's question, a decision, a stuck task or a plan that didn't work out.
struct Card: Codable, Sendable {
    var text: String
    var options: [HQQuestion.Option] = []
    var recommended: String?
    var kind: String

    static let again = "Try again"
    /// The owner sends a meeting's card back with a question.
    static let anotherRound = "Ask another round"
    /// A task that ran out of tries.
    static let stuckKind = "stuck"
    /// A goal the CEO couldn't plan.
    static let planKind = "plan"
    /// The CEO's one question before it plans in a project of the owner's.
    static let understandKind = "understand"

    static let replan = HQQuestion.Option(
        label: "Ask the CEO to re-plan this task", detail: "The CEO changes who does it, what it gets or its steps")
    static let replanAsSuggested = "Re-plan it as the CEO suggests"
    static let suggestionPrefix = "Do what the "
    /// The CEO's own words as a button. The answer goes to the employee; it isn't a wish for a new plan.
    static let ceoSuggests = "Do what the CEO suggests"
    static let sizeKind = "size"
    static let biggerModel = "Use a bigger model"

    /// The question and everything that can be picked, for spotting the owner's topics.
    var words: String { ([text] + options.map { "\($0.label): \($0.detail ?? "")" }).joined(separator: "\n") }

    /// With the CEO's recommendation as its first button (plan part 14).
    func recommending(_ choice: String?) -> Card {
        guard let choice = choice?.trimmingCharacters(in: .whitespacesAndNewlines), !choice.isEmpty else { return self }
        var card = self
        let known = options.firstIndex { option in
            guard choice.lowercased().hasPrefix(option.label.lowercased()) else { return false }
            let next = choice.dropFirst(option.label.count).first
            return next.map { !$0.isLetter && !$0.isNumber } ?? true
        }
        let first = known.map { card.options.remove(at: $0) } ?? .init(label: Self.ceoSuggests, detail: choice)
        card.options.insert(first, at: 0)
        card.recommended = first.label
        return card
    }

    /// A task that asks for a bigger model, when the owner wants to be asked.
    static func size(_ task: PlanTask, reason: String) -> Card {
        Card(
            text:
                "The \(task.role.replacingOccurrences(of: "-", with: " ")) says \"\(task.title)\" is beyond the "
                + "model it runs on: \(reason)",
            options: [.init(label: biggerModel, detail: "It goes on where it is"), .init(label: "Stay on this one")],
            recommended: biggerModel, kind: sizeKind)
    }

    /// An employee can't do its task: why, its own suggestion as a button, and a new plan. "Try once more" is there
    /// only when the reason might pass (trial findings 19 and 20).
    static func cannot(
        _ task: PlanTask, reason: String, suggestion: String?, blocker: Blocker, ran: String? = nil
    ) -> Card {
        let role = task.role.replacingOccurrences(of: "-", with: " ")
        let why =
            switch blocker {
            case .hard: ran ?? "A bigger model isn't available."
            case .permissions: "Its role isn't allowed to do something the task needs, so a bigger model wouldn't help."
            case .inputs: "Something it was to work from isn't there, so a bigger model wouldn't help."
            }
        var options: [HQQuestion.Option] = []
        if let suggestion, !suggestion.isEmpty {
            options.append(.init(label: "\(suggestionPrefix)\(role) suggests", detail: suggestion))
        }
        options.append(replan)
        if blocker == .hard { options.append(.init(label: "Try once more", detail: "on the same model")) }
        return Card(
            text: "The \(role) can't finish \"\(task.title)\": \(reason)\n\n\(why)", options: options,
            recommended: replan.label, kind: "technical")
    }

    /// The card for a task that stopped with nothing but a reason.
    static func stuck(_ detail: String?) -> Card {
        Card(
            text: detail ?? "This task stopped and needs you.",
            options: [.init(label: again, detail: "The task starts again from the team's latest files")],
            kind: stuckKind)
    }

    /// With **Ask the CEO to re-plan this task** on it, so a card never offers only another try (trial finding 20).
    /// A meeting's decision card keeps the meeting's options: its answer becomes a precedent.
    func withReplan() -> Card {
        guard kind != "decision", !options.contains(where: { $0.label == Self.replan.label }) else { return self }
        var card = self
        card.options.append(Self.replan)
        return card
    }

    /// With anything that looks like a key taken out: cards quote what agents and commands said.
    func redacted(_ redactor: Redactor) -> Card {
        var card = self
        card.text = redactor.redact(text)
        card.options = options.map { .init(label: redactor.redact($0.label), detail: $0.detail.map(redactor.redact)) }
        return card
    }

    func insert(_ db: Database, goal: String, task: String, session: String, at now: Date) throws {
        let json = try optionsJSON()
        let mine = QuestionRecord.filter(Column("goal_id") == goal && Column("task_id") == task)
        // One card per stuck task: an open one is brought up to date where it is (trial finding 28b).
        if var open = try mine.filter(Column("state") == "pending").fetchOne(db) {
            (open.question, open.optionsJson, open.recommended, open.kind) = (text, json, recommended, kind)
            return try open.update(db)
        }
        let count = try mine.fetchCount(db)
        try QuestionRecord(
            id: "q-\(goal)-\(task)-\(count + 1)", sessionId: session, goalId: goal, taskId: task,
            question: text, optionsJson: json, recommended: recommended, kind: kind,
            createdAt: now
        ).insert(db)
    }
}

extension HQQuestion {
    init(_ card: Card) {
        self.init(question: card.text, options: card.options, recommended: card.recommended, kind: card.kind)
    }
}

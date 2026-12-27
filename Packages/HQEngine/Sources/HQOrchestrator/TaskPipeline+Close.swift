import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

extension Card {
    /// A goal whose awaited goal was discarded.
    static let afterKind = "after"
    static let close = HQQuestion.Option(
        label: "Close this goal", detail: "Nothing starts again. Its history is kept and its files go to the Trash")
    static let closeAndRestart = "Close this goal and restart it"

    static func after(_ title: String) -> Card {
        Card(
            text: "This goal builds on \u{201C}\(title)\u{201D}, which you discarded. Nothing has started.",
            options: [close, .init(label: "Start it without that goal", detail: "From an empty project")],
            kind: afterKind)
    }

    /// A title that fits in a button; a button's label ends at its first colon.
    static func short(_ title: String) -> String {
        let plain = title.replacing(":", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.count > 60 ? String(plain.prefix(59)) + "\u{2026}" : plain
    }

    static func closing(after goal: GoalRecord?) -> [HQQuestion.Option] {
        guard let goal else { return [close] }
        let name = "\u{201C}\(short(goal.title))\u{201D}"
        let restart =
            goal.state == .merged
            ? HQQuestion.Option(
                label: "\(closeAndRestart) from \(name)",
                detail: "It starts now with the same plan, from that goal's merged files")
            : HQQuestion.Option(
                label: "\(closeAndRestart) when \(name) is merged",
                detail: "HQ keeps the plan and starts it by itself then, from that goal's files")
        return [restart, close]
    }

    struct Closing: Equatable { var restarts: Bool }

    static func closes(_ text: String) -> Closing? {
        let label = text.components(separatedBy: ": ").first?.lowercased() ?? ""
        guard
            label.range(of: "^close (this|the) (goal|run)($|[.,;]| and | now| then)", options: .regularExpression)
                != nil
        else { return nil }
        let again = label.range(of: "\\b(re-?start|re-?run|again|later)", options: .regularExpression) != nil
        return Closing(restarts: again)
    }

    /// The owner's answer closes the goal: one of HQ's buttons, or the same words on a card about a stuck task.
    static func closes(_ answer: String, _ question: QuestionRecord) -> Closing? {
        let isOurs = question.optionsJson.contains("\"\(close.label)\"")
        guard isOurs || question.kind == stuckKind || TaskPipeline.isTheCEOs(question.question) else { return nil }
        return closes(answer)
    }

    /// The CEO's "Close this goal" options, which did nothing by themselves, become HQ's, which do it.
    func withWorkingClose(_ closing: [HQQuestion.Option]) -> Card {
        guard kind == Self.stuckKind || TaskPipeline.isTheCEOs(text),
            let index = options.firstIndex(where: { Self.closes($0.label) != nil && !closing.contains($0) })
        else { return self }
        var card = self
        let wasRecommended = recommended.map { Self.closes($0) != nil } ?? false
        card.options.removeAll { Self.closes($0.label) != nil }
        card.options.insert(contentsOf: closing, at: min(index, card.options.count))
        if wasRecommended { card.recommended = closing.first?.label }
        return card
    }
}

/// Closing a goal that can't go on, and never asking the owner twice (trial finding 28).
extension TaskPipeline {
    static let couldNot = "The CEO couldn't turn your answer into a new plan"
    static let needsGoalKind = "goal.needs_goal"

    static func isTheCEOs(_ question: String) -> Bool {
        question.hasPrefix(ceoAsks) || question.hasPrefix(couldNot)
    }

    /// What went wrong, without the questions an earlier card put in front of it.
    static func reason(_ text: String) -> String {
        text.components(separatedBy: "\n\n").drop(while: isTheCEOs).joined(separator: "\n\n")
    }

    /// A card an older HQ let grow, with only its newest question.
    static func oneQuestion(_ text: String) -> String {
        let parts = text.components(separatedBy: "\n\n")
        guard let first = parts.first, isTheCEOs(first) else { return text }
        return [first, reason(text)].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// What was asked about this task and what the owner said.
    func answered(_ task: String) throws -> [(question: String, answer: String)] {
        try store.read { db in
            try QuestionRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task && Column("answer") != nil
            ).order(Column("rowid")).fetchAll(db)
        }.compactMap { record in
            let first = Self.isTheCEOs(record.question) ? record.question.components(separatedBy: "\n\n").first : nil
            return record.answer.map { (first ?? Self.reason(record.question), $0) }
        }
    }

    /// The CEO asks what the owner has answered, in the same words or others: what to tell it. Nil for a new question.
    static func asksAgain(_ reply: ReplanBlock, _ answers: [(question: String, answer: String)]) -> String? {
        guard [.owner, .close].contains(reply.decision), let question = reply.question,
            let same = answers.last(where: { isTheCEOs($0.question) && GoalLinks.isSame($0.question, question) })
        else { return nil }
        return """
            You asked the owner that already, and they answered: \(same.answer)
            Don't ask it again. Carry their answer out now with "change" or "retry".
            """
    }

    func closing(words: String) throws -> [HQQuestion.Option] { try store.closing(goal, words: words) }

    func workingClose(_ card: Card) throws -> Card {
        card.withWorkingClose(try closing(words: card.text))
    }

    /// The CEO says only closing helps: one click does it.
    func askToClose(_ task: PlanTask, _ reply: ReplanBlock, detail: String) throws -> Step {
        let named = try reply.afterGoal.flatMap { id in try store.otherGoals(than: goal).first { $0.id == id } }
        var asked = reply
        let options = try named.map { Card.closing(after: $0) } ?? closing(words: "\(reply.question ?? "")\n\(detail)")
        asked.question = reply.question ?? "This goal can't go on as it is. Shall HQ close it?"
        (asked.options, asked.recommended) = (options, options.first?.label)
        return try askOwner(task, asked, detail: detail)
    }

    /// Work that isn't there because it belongs to a goal this one names: HQ knows what to do, so no CEO run is spent.
    /// Once per task: after another answer the CEO looks at it.
    func missingGoal(_ task: PlanTask, _ why: String) throws -> Card? {
        guard goal.afterGoalId == nil, GoalLinks.namesAGoal(goal.title + "\n" + goal.prompt),
            try count(Self.needsGoalKind, task: task.id) == 0,
            let other = try store.awaited(by: goal, words: why)
        else { return nil }
        try event(task.id, Self.needsGoalKind, ["goal": .string(other.id)])
        let options = Card.closing(after: other)
        return Card(
            text: "This goal needs the work of \u{201C}\(other.title)\u{201D}, which isn't in it.\n\n\(why)",
            options: options, recommended: options.first?.label, kind: Card.stuckKind)
    }
}

extension Prompts {
    /// The owner's other goals, for the CEO to link to.
    static func otherGoals(_ goals: [GoalRecord], planning: Bool = true) -> String {
        guard !goals.isEmpty else { return "" }
        let list = goals.suffix(30).map { goal in
            let state = goal.state == .merged ? "merged" : "not merged yet"
            return "- \(goal.id): \u{201C}\(Condense.log(goal.title, limit: 120))\u{201D} (\(state))"
        }
        var text = "\n\nThe owner's other goals, oldest first:\n" + list.joined(separator: "\n")
        if planning {
            text += """

                When this goal needs another one's work ("after goal 1", "the website from goal 1"), put \
                "after_goal": "that goal's id" at the top of your plan. HQ then waits until the owner has merged it \
                and starts this goal from its files, so plan as if they are there, and never plan a task that waits \
                for it. The owner may number goals from a list of their own: go by what the goal is about. If this \
                goal names another but doesn't need its work, put "after_goal": "none".
                """
        }
        return text
    }

    static func settled(_ answers: [(question: String, answer: String)]) -> String? {
        guard !answers.isEmpty else { return nil }
        return "The owner has already answered; never ask these again:\n"
            + answers.map { "- \(Condense.log($0.question, limit: 400)) \u{2192} \($0.answer)" }.joined(separator: "\n")
    }
}

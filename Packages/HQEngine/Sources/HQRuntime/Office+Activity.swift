import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// A line in the company's Activity feed.
public struct ActivityEntry: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable { case goals, tasks, people, decisions, trouble }
    public var id: Int64
    public var date: Date
    public var kind: Kind
    public var text: String
    public var goal: String?
    public var goalTitle: String?
    public var employee: String?
}

/// The events the feed tells, each with its group and its sentence.
struct ActivityWords: Sendable {
    /// What a sentence can use: the titles in quotes, and the event's own facts.
    struct Facts: Sendable {
        var goal: String
        var task: String
        var values: [String: JSONValue]
        func text(_ key: String) -> String { values[key]?.stringValue ?? "" }
        var who: String { values["name"]?.stringValue ?? "Someone" }
    }

    var kind: ActivityEntry.Kind
    var sentence: @Sendable (Facts) -> String

    init(_ kind: ActivityEntry.Kind, _ sentence: @escaping @Sendable (Facts) -> String) {
        (self.kind, self.sentence) = (kind, sentence)
    }

    static let all: [String: ActivityWords] = goals.merging(tasks) { $1 }.merging(company) { $1 }

    private static let goals: [String: ActivityWords] = [
        "goal.created": .init(.goals) { "You gave the CEO \($0.goal)" },
        "goal.planned": .init(.goals) {
            let count = $0.values["tasks"]?.intValue ?? 0
            return "The CEO planned \($0.goal)" + (count > 0 ? ": \(count) \(count == 1 ? "task" : "tasks")" : "")
        },
        "goal.ready_to_merge": .init(.goals) { "The Report for \($0.goal) is ready" },
        "goal.merged": .init(.goals) { "You merged \($0.goal)" },
        "goal.discarded": .init(.goals) { "You discarded \($0.goal)" },
        "goal.brought": .init(.goals) { "You copied the work of \($0.goal) into a folder" },
        "goal.restarted": .init(.goals) { "\($0.goal) starts again as a new goal" },
        "plan.approved": .init(.goals) { "You approved the plan for \($0.goal)" },
        "plan.problem": .init(.trouble) { "The CEO couldn't plan \($0.goal)" },
    ]

    private static let tasks: [String: ActivityWords] = [
        "task.done": .init(.tasks) { "Finished \($0.task)" },
        "task.failed": .init(.trouble) { "\($0.task) failed" },
        "task.blocked": .init(.trouble) { "\($0.task) stopped and waits" },
        "task.paused": .init(.tasks) { "You paused \($0.task)" },
        "task.stopped": .init(.tasks) { "You stopped \($0.task)" },
        "task.message": .init(.tasks) { "You wrote about \($0.task): \($0.text("text"))" },
        "task.replanned": .init(.decisions) { "The CEO changed the plan for \($0.task)" },
        "task.asleep": .init(.trouble) { "\($0.task) sleeps until your usage limit resets" },
        "verdict": .init(.tasks) {
            let check = $0.text("purpose") == "qa" ? "its test" : "its review"
            return "\($0.task) \($0.values["pass"]?.boolValue == true ? "passed" : "didn't pass") \(check)"
        },
        "brain.limited": .init(.trouble) {
            "\(Brain(rawValue: $0.text("brain"))?.title ?? "A brain") reached its plan's limit at \($0.task)"
        },
        "meeting.held": .init(.decisions) { "A meeting decided about \($0.task)" },
    ]

    private static let company: [String: ActivityWords] = [
        "ceo.overturned": .init(.decisions) { _ in "You overturned a decision of the CEO's" },
        "approval.answered": .init(.decisions) {
            "You \($0.text("answer") == "deny" ? "said no to" : "allowed") a command"
        },
        "question.answered": .init(.decisions) { _ in "You answered a question" },
        "staff.hired": .init(.people) { "\($0.who) joined for a while" },
        "staff.released": .init(.people) { "\($0.who) left" },
        "brain.on": .init(.decisions) { "You turned on \($0.text("brain"))" },
        "brain.off": .init(.decisions) { "You signed out of \($0.text("brain")) and turned it off" },
        "brain.installed": .init(.decisions) { "You installed \($0.text("brain")): \($0.text("command"))" },
        "brain.signed-in": .init(.decisions) { "You signed in to \($0.text("brain"))" },
        "engine.emergency_stop": .init(.trouble) { _ in "You pressed Emergency stop" },
    ]
}

extension Office {
    /// What happened in the company, newest first, one page at a time. The demo's made-up work isn't in it.
    public func activity(_ kind: ActivityEntry.Kind? = nil, before: Int64? = nil, limit: Int = 60) throws
        -> [ActivityEntry]
    {
        let kinds = ActivityWords.all.filter { kind == nil || $0.value.kind == kind }.keys.sorted()
        return try store.read { db in
            var query = EventRecord.filter(
                kinds.contains(Column("kind")) && (Column("goal_id") == nil || Column("goal_id") != DemoGoal.id))
            if let before { query = query.filter(Column("seq") < before) }
            let events = try query.order(Column("seq").desc).limit(limit).fetchAll(db)
            let goals = try GoalRecord.filter(Set(events.compactMap(\.goalId)).contains(Column("id"))).fetchAll(db)
            let titles = Dictionary(goals.map { ($0.id, $0.title) }) { first, _ in first }
            return try events.compactMap { try Self.entry($0, titles, db) }
        }
    }

    private static func entry(_ event: EventRecord, _ titles: [String: String], _ db: Database) throws
        -> ActivityEntry?
    {
        guard let seq = event.seq, let words = ActivityWords.all[event.kind] else { return nil }
        let values = payload(event), title = event.goalId.flatMap { titles[$0] }
        var task: TaskRecord?
        if let goal = event.goalId, let id = event.taskId ?? values["task"]?.stringValue {
            task = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": id])
        }
        let facts = ActivityWords.Facts(
            goal: "\u{201C}\(title ?? "a goal")\u{201D}", task: "\u{201C}\(task?.title ?? "a task")\u{201D}",
            values: values)
        return ActivityEntry(
            id: seq, date: event.timestamp, kind: words.kind, text: words.sentence(facts), goal: event.goalId,
            goalTitle: title, employee: task?.who ?? event.employeeId)
    }
}

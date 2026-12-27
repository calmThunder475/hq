import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// A decision meeting: who sat in, what was said, and what came of it.
public struct MeetingEntry: Sendable, Equatable, Identifiable {
    public enum Ending: Sendable, Equatable {
        /// It is going on now.
        case live
        /// Its card waits in the owner's Inbox.
        case waiting
        case owner(String)
        case ceo(String, why: String)
        /// It stopped early: its goal was discarded or its task went on without it.
        case cut
    }

    public var id: Int64
    public var goal: String
    public var goalTitle: String
    public var task: String
    public var taskTitle: String
    public var question: String
    /// Role slugs, without the CEO, who leads every meeting.
    public var attendees: [String]
    public var started: Date
    public var ending: Ending
    public var transcript: URL?

    /// "goal/task", as the office names a meeting.
    public var place: String { "\(goal)/\(task)" }
}

/// One thing said in a meeting.
public struct MeetingPart: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case brief, position
        case round(Int)
    }
    public var id: Int
    public var kind: Kind
    /// A role slug; nil for the owner, and "ceo" for the brief.
    public var role: String?
    public var text: String

    static let owner = "The owner adds"

    /// The transcript as the meeting wrote it. Only an attendee's name starts a new part, so a heading in someone's
    /// words stays in their words.
    public static func parts(of transcript: String, attendees: [String]) -> [MeetingPart] {
        var parts: [MeetingPart] = [], kind = Kind.brief, isIn = false, fence = false
        for line in transcript.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                if fence || line.hasPrefix("```hq-") {
                    // The machine's part of an answer.
                    fence.toggle()
                    continue
                }
            }
            if fence { continue }
            if let next = section(line) {
                (kind, isIn) = (next, next == .brief)
                if isIn { parts.append(MeetingPart(id: parts.count, kind: kind, role: "ceo", text: "")) }
            } else if kind != .brief, line.hasPrefix("### "),
                case let name = String(line.dropFirst(4)), name == owner || attendees.contains(name)
            {
                parts.append(
                    MeetingPart(id: parts.count, kind: kind, role: name == owner ? nil : name, text: ""))
                isIn = true
            } else if isIn, !(kind == .brief && line.hasPrefix("Attendees: ")) {
                parts[parts.count - 1].text += line + "\n"
            }
        }
        return parts.map { part in
            var part = part
            part.text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return part
        }
    }

    private static func section(_ line: String) -> Kind? {
        if line == "## Brief" { return .brief }
        if line == "## Positions" { return .position }
        guard line.hasPrefix("## Round "), let number = Int(line.dropFirst(9)) else { return nil }
        return .round(number)
    }
}

extension Office {
    /// Every decision meeting, newest first.
    public func meetings(limit: Int = 100) throws -> [MeetingEntry] {
        try store.read { db in
            let goals = Dictionary(
                uniqueKeysWithValues: try GoalRecord.fetchAll(db).map { ($0.id, $0) })
            let kinds = ["meeting.started", "meeting.held"]
            let starts = try EventRecord.filter(Column("kind") == kinds[0]).order(Column("seq").desc).limit(limit)
                .fetchAll(db)
            var files: Set<URL> = []
            return try starts.compactMap { start in
                guard let seq = start.seq, let goal = start.goalId.flatMap({ goals[$0] }), let task = start.taskId
                else { return nil }
                let mine = Column("goal_id") == goal.id && Column("task_id") == task
                let next = try EventRecord.filter(mine && kinds.contains(Column("kind")) && Column("seq") > seq)
                    .order(Column("seq")).fetchOne(db)
                let held = next?.kind == kinds[1] ? next : nil
                let record = try TaskRecord.filter(Column("goal_id") == goal.id && Column("id") == task).fetchOne(db)
                let words = Self.payload(start), end = held.map(Self.payload)
                let file = (end?["transcript"] ?? words["transcript"])?.stringValue.map { URL(filePath: $0) }
                // One that went on for another round is one meeting.
                if let file, !files.insert(file).inserted { return nil }
                var entry = MeetingEntry(
                    id: seq, goal: goal.id, goalTitle: goal.title, task: task, taskTitle: record?.title ?? task,
                    question: words["question"]?.stringValue ?? file.flatMap(Self.question) ?? "A decision",
                    attendees: words["attendees"]?.stringValue?.components(separatedBy: ", ") ?? [],
                    started: start.timestamp, ending: .cut, transcript: file)
                if let held {
                    entry.ending = try Self.ending(goal.id, task, held: held.timestamp, db)
                } else if next == nil, goal.state == .running, record?.taskState == .working {
                    entry.ending = .live
                }
                return entry
            }
        }
    }

    /// The first call made on this task once its meeting was over.
    private static func ending(_ goal: String, _ task: String, held: Date, _ db: Database) throws -> MeetingEntry.Ending
    {
        let mine = Column("goal_id") == goal && Column("task_id") == task && Column("created_at") >= held
        let card = try QuestionRecord.filter(mine && Column("kind") == "decision").order(Column("created_at"))
            .fetchOne(db)
        let topics = [DecisionTopic.meeting, .unsure].map(\.rawValue)
        let made = try DecisionRecord.filter(mine && topics.contains(Column("topic"))).order(Column("created_at"))
            .fetchOne(db)
        if let made, made.createdAt <= card?.createdAt ?? .distantFuture { return .ceo(made.choice, why: made.why) }
        guard let card else { return .cut }
        if card.state == "pending" { return .waiting }
        return card.answer.map { .owner($0) } ?? .cut
    }

    /// Meetings from before their start said it have it in the notes' first line.
    private static func question(_ file: URL) -> String? {
        let start = "# Decision meeting: "
        let line = (try? String(contentsOf: file, encoding: .utf8))?.components(separatedBy: "\n").first ?? ""
        return line.hasPrefix(start) ? String(line.dropFirst(start.count)) : nil
    }

    /// What was said, also while the meeting goes on.
    nonisolated public func transcript(of meeting: MeetingEntry) -> [MeetingPart] {
        guard let file = meeting.transcript, let text = try? String(contentsOf: file, encoding: .utf8) else {
            return []
        }
        return MeetingPart.parts(of: text, attendees: meeting.attendees)
    }

    /// The owner's fact or question, answered in the next round.
    public func addToMeeting(_ meeting: MeetingEntry, _ text: String) throws {
        try orchestrator.addMeetingNote(goal: meeting.goal, task: meeting.task, text: text)
    }

    public static let meetingBudgets = [75_000, 150_000, 300_000, 600_000]

    nonisolated public var meetingBudget: Int {
        (try? store.setting(Int.self, Orchestrator.meetingBudgetKey)) ?? OrchestratorConfig().meetingTokenBudget
    }
    nonisolated public func setMeetingBudget(_ tokens: Int) throws {
        try store.setSetting(tokens, Orchestrator.meetingBudgetKey)
    }
}

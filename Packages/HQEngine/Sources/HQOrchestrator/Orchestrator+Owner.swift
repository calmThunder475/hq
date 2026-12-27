import Foundation
import GRDB
import HQModel
import HQStore

/// What the owner does to one task from its employee's inspector: a message, and Stop. Pause and Resume are in
/// `Orchestrator+Recovery`.
extension Orchestrator {
    /// Why a message can't reach someone now, in words for the owner.
    public enum MessageProblem: Error, Equatable, CustomStringConvertible {
        case empty, notStarted, finished, waitsForAnswer, asleep, inMeeting

        public var description: String {
            switch self {
            case .empty: "Write something first."
            case .notStarted: "They haven't started this task yet."
            case .finished: "This task is finished."
            case .waitsForAnswer: "They wait for your answer. Give it on the card in your Inbox."
            case .asleep: "They sleep until your usage limit resets. Write to them then."
            case .inMeeting: "The CEO or a meeting is busy with this task. Write once they are back at work."
            }
        }
    }

    /// Gives someone the owner's words. A run in progress ends and its session goes on with the message; a paused one
    /// reads it when the owner resumes it.
    public func send(_ text: String, goal: String, task: String) throws {
        let words = store.redactor.redact(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !words.isEmpty else { throw MessageProblem.empty }
        let run = live.pulses.first { $0.goal == goal && $0.task == task }
        if run?.purpose == .meeting || task == "plan" { throw MessageProblem.inMeeting }
        let now = store.now()
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": task]) else {
                throw MessageProblem.notStarted
            }
            switch record.taskState {
            case .done, .failed: throw MessageProblem.finished
            case .blocked: throw MessageProblem.waitsForAnswer
            case .asleep: throw MessageProblem.asleep
            case .paused where record.sessionId != nil: break
            case .working where run != nil, .inReview where run != nil: break
            default: throw MessageProblem.notStarted
            }
            // Two messages in a row both arrive.
            let waiting = TaskPipeline.ownersWords(record).map { $0 + "\n" } ?? TaskPipeline.ownerSays
            record.resumeNote = waiting + words
            record.updatedAt = now
            try record.update(db)
        }
        live.stop(goal: goal, task: task)
        try note(goal: goal, task: task, "task.message", ["text": .string(words)])
    }

    /// Ends the task's run now. Nothing starts again until the owner answers its card.
    public func stop(goal: String, task: String) async throws {
        let now = store.now(), card = Card.stuck("You stopped this task.").withReplan()
        let stopped = try store.write { db -> Bool in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": task]),
                [.planned, .working, .inReview, .paused].contains(record.taskState)
            else { return false }
            record.detail = card.text
            // The next run starts afresh with the owner's answer.
            (record.resumePurpose, record.resumeNote) = (nil, nil)
            record.set(.blocked(.decision), at: now)
            try record.update(db)
            try card.insert(db, goal: goal, task: task, session: record.sessionId ?? "", at: now)
            return true
        }
        guard stopped else { return }
        await slots.withdraw(goal: goal, task: task)
        live.stop(goal: goal, task: task)
        try note(goal: goal, task: task, "task.stopped", [:])
    }
}

extension TaskPipeline {
    static let ownerSays = "The owner says:\n"

    /// What happened to a task while its run was live.
    enum Interruption { case none, paused, stopped, spokenTo }

    static func ownersWords(_ record: TaskRecord) -> String? {
        record.resumeNote.flatMap { $0.hasPrefix(ownerSays) ? $0 : nil }
    }

    func interrupted(_ id: String, since record: TaskRecord) throws -> Interruption {
        let now = try load(id)
        switch now.taskState {
        case .paused: return .paused
        case .blocked(.decision): return .stopped
        default: return now.resumeNote != record.resumeNote && Self.ownersWords(now) != nil ? .spokenTo : .none
        }
    }
}

import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

extension TaskPipeline {
    /// Blocks a task and, in the same write, files the card it waits on, so it never waits for an answer nobody was
    /// asked for (trial finding 16). A decision with no card of its own gets one made from its reason.
    func block(_ id: String, _ reason: BlockReason, resumePurpose: RunPurpose?, detail: String?, card: Card? = nil)
        throws
    {
        let now = store.now()
        let card = card ?? (reason == .decision ? (hasCEO ? .stuck(detail).withReplan() : .stuck(detail)) : nil)
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal.id, "id": id]) else { return }
            record.resumePurpose = resumePurpose?.rawValue
            if let detail { record.detail = detail }
            record.set(.blocked(reason), at: now)
            try record.update(db)
            try card?.redacted(store.redactor).insert(
                db, goal: goal.id, task: id, session: record.sessionId ?? "", at: now)
        }
        try event(id, "task.blocked", ["reason": .string(reason.rawValue)])
    }

    /// A held run takes a moment to end, and the owner may answer its card before it has. Then the task goes
    /// straight on with that answer; otherwise it blocks until the answer comes. One write, so none is lost.
    func waits(for approval: String, _ id: String, _ purpose: RunPurpose) throws -> Bool {
        let now = store.now()
        let waits = try store.write { db -> Bool in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal.id, "id": id]) else { return true }
            record.resumePurpose = purpose.rawValue
            if let answered = try ApprovalRecord.fetchOne(db, key: approval), answered.state != .pending {
                record.resumeNote = try Orchestrator.resumeNote(answered: answered, db)
                try record.update(db)
                return false
            }
            record.set(.blocked(.approval), at: now)
            try record.update(db)
            return true
        }
        if waits { try event(id, "task.blocked", ["reason": .string(BlockReason.approval.rawValue)]) }
        return waits
    }

    func fail(_ id: String, _ detail: String) throws {
        try update(id) {
            $0.detail = detail
            $0.set(.failed, at: store.now())
        }
        try event(id, "task.failed", ["error": .string(detail)])
    }

    func load(_ id: String) throws -> TaskRecord {
        try store.read { db in
            guard let record = try TaskRecord.fetchOne(db, key: ["goal_id": goal.id, "id": id]) else {
                throw OrchestratorError.unknownGoal("\(goal.id)/\(id)")
            }
            return record
        }
    }

    func update(_ id: String, _ change: @Sendable (inout TaskRecord) -> Void) throws {
        try store.write { db in
            guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal.id, "id": id]) else { return }
            change(&record)
            try record.update(db)
        }
    }

    func event(_ id: String, _ kind: String, _ payload: [String: JSONValue]) throws {
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: kind, payload: JSONValue.object(payload).encodedString, goalId: goal.id,
                taskId: id))
    }
}

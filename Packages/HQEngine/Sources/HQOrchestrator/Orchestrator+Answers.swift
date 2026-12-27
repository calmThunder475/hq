import Foundation
import GRDB
import HQApprovals
import HQModel
import HQStore

/// The owner's answers to approvals, questions and cards.
extension Orchestrator {
    /// Allow writes a single-use grant (30-minute expiry) and resumes the session; Deny resumes it with the reason.
    public func answerApproval(_ id: String, allow: Bool, note ownerNote: String? = nil) throws {
        try answerApproval(id, answer: allow ? .allowOnce : .deny, note: ownerNote)
    }

    /// Answers an Inbox approval. Every Allow writes a single-use grant for the held call (30-minute expiry);
    /// **Always for this employee** also writes a persistent grant for the call's pattern, and **Allow network**
    /// also adds the chosen domains to this run's sandbox (they end with the run). Then the session resumes.
    public func answerApproval(_ id: String, answer: ApprovalAnswer, note ownerNote: String? = nil) throws {
        let now = store.now()
        let expiry = now.addingTimeInterval(config.timeouts.grantExpiry.timeInterval)
        let approval = try store.write { db -> ApprovalRecord in
            guard var approval = try ApprovalRecord.fetchOne(db, key: id) else {
                throw OrchestratorError.unknownApproval(id)
            }
            guard approval.state == .pending else { throw OrchestratorError.notAnswerable(id) }
            let extra = try Self.grants(for: answer, approval, db: db, now: now)
            approval.state = answer == .deny ? .denied : .allowed
            approval.note = ownerNote
            approval.answeredAt = now
            try approval.update(db)
            try Self.resume(
                db, goal: approval.goalId, task: approval.taskId,
                note: Self.resumeNote(answer, approval, ownerNote), at: now)
            guard answer != .deny else { return approval }
            var grant = GrantRecord(
                kind: "single", sessionId: approval.sessionId, tool: approval.tool, match: approval.inputHash,
                approvalId: id, createdAt: now, expiresAt: expiry)
            try grant.insert(db)
            for var other in extra { try other.insert(db) }
            return approval
        }
        try note(goal: approval.goalId, "approval.answered", ["id": .string(id), "answer": .string(answer.name)])
        try record(
            OwnerDecision(
                action: .answerApproval, id: id, task: approval.taskId, allow: answer != .deny, text: ownerNote),
            goal: approval.goalId)
    }

    /// The owner's fact or question for a task's running decision meeting, read at the start of the next round.
    public nonisolated func addMeetingNote(goal: String, task: String, text: String) throws {
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: "meeting.note",
                payload: JSONValue.object(["text": .string(store.redactor.redact(text))]).encodedString, goalId: goal,
                taskId: task))
    }

    static let ownerAnswered = "The owner answered: "
    public static func anotherRound(_ text: String) -> String { "\(Card.anotherRound): \(text)" }

    public func answerQuestion(_ id: String, answer: String) throws {
        let now = store.now()
        let question = try store.write { db -> QuestionRecord in
            guard var question = try QuestionRecord.fetchOne(db, key: id) else {
                throw OrchestratorError.unknownQuestion(id)
            }
            guard question.state == "pending" else { throw OrchestratorError.notAnswerable(id) }
            question.state = "answered"
            question.answer = answer
            question.answeredAt = now
            try question.update(db)
            try Self.resume(
                db, goal: question.goalId, task: question.taskId, note: Self.ownerAnswered + answer, at: now)
            return question
        }
        if question.kind == Card.webKind, answer.hasPrefix(Card.webAlways) { try setWebAlwaysAllowed(true) }
        if question.kind == Card.sizeKind, answer.hasPrefix(Card.biggerModel) { try stepUp(question) }
        // Anything but Close on this card means: go on without the goal it waited for.
        if question.kind == Card.afterKind { try setGoal(question.goalId) { $0.afterGoalId = nil } }
        if Self.isPrecedent(question, answer) {
            // The owner's call is a precedent every later run and the CEO see (owner changes b, part 8; plan part 14).
            let notes = MemoryNotes(dataRoot: store.paths.dataRoot)
            try notes.append(
                ["\(question.question.components(separatedBy: "\n").first ?? "") → \(answer)"],
                to: notes.precedents, title: "Precedents: the owner's earlier calls", redactor: store.redactor)
        }
        try note(goal: question.goalId, "question.answered", ["id": .string(id)])
        try record(
            OwnerDecision(action: .answerQuestion, id: id, task: question.taskId, text: answer), goal: question.goalId)
    }

    /// A real choice of the owner's, not a button that only moves a stuck task on.
    static func isPrecedent(_ question: QuestionRecord, _ answer: String) -> Bool {
        if question.kind == "decision" { return !answer.hasPrefix(Card.anotherRound) }
        guard ["technical", "product", "prose"].contains(question.kind ?? "technical") else { return false }
        let moves = [Card.again, "Try once more", Card.replan.label, Card.replanAsSuggested, Card.suggestionPrefix]
        return !moves.contains { answer.hasPrefix($0) } || answer.hasPrefix(Card.ceoSuggests)
    }

    /// The owner allowed the bigger model a task asked for.
    private func stepUp(_ question: QuestionRecord) throws {
        let mine = Column("goal_id") == question.goalId && Column("task_id") == question.taskId
        let last = try store.read { db in
            try SessionRecord.filter(mine && Column("purpose") == "work").order(Column("rowid").desc).fetchOne(db)
        }?.route
        guard let last, let above = last.tier.above else { return }
        try note(
            goal: question.goalId, task: question.taskId, ModelRouter.stepUpKind,
            ["from": .string(last.tier.rawValue), "to": .string(above.rawValue), "why": .string("you allowed it")])
    }

    /// Hands the owner's answer to a blocked task, in the same write as the answer; it goes back to work on the next
    /// `advance`. A paused task stays paused with the answer kept. A task whose held run is still ending is left
    /// alone: it reads the answer when that run has ended (`TaskPipeline.waits`).
    static func resume(_ db: Database, goal: String, task: String, note: String, at now: Date) throws {
        guard var record = try TaskRecord.fetchOne(db, key: ["goal_id": goal, "id": task]) else { return }
        switch record.taskState {
        case .blocked(.decision)? where record.resumePurpose == nil && record.phase == .build:
            // Out of review rounds: the stored session is the reviewer's, so the work starts afresh with the answer
            // and what went wrong as its notes.
            record.notes = note + (record.detail.map { "\n\nWhat went wrong before:\n\($0)" } ?? "")
            record.detail = nil
            record.sessionId = nil
            record.resumeNote = nil
            record.reviewRound = 0
            record.set(.working, at: now)
            return try record.update(db)
        case .blocked?: record.set(.working, at: now)
        // A pause (or Emergency stop) outlives the answer: the note waits for the owner's unpause.
        case .paused?: break
        default: return
        }
        record.resumeNote = note
        try record.update(db)
    }

    /// The note for an approval that was answered already, rebuilt from its record and grants.
    static func resumeNote(answered approval: ApprovalRecord, _ db: Database) throws -> String {
        let grants = try GrantRecord.filter(Column("approval_id") == approval.id).fetchAll(db)
        let domains = grants.filter { $0.kind == "network" }.map(\.match)
        let answer: ApprovalAnswer =
            if approval.state != .allowed {
                .deny
            } else if !domains.isEmpty {
                .allowNetwork(domains: domains)
            } else {
                grants.contains { $0.kind == "persistent" } ? .alwaysForEmployee : .allowOnce
            }
        return resumeNote(answer, approval, approval.note)
    }
}

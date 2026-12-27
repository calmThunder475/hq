import Foundation
import GRDB
import HQModel
import HQStore

extension TrainingBook {
    /// A finished session, as it goes in the book.
    public struct Entry: Sendable, Equatable {
        public var learned: [String] = []
        public var scores: [DrillScore] = []
        public var proposals: [CardProposal] = []
        /// Notes before and after tidying; nil when they stay as they are.
        public var notes: (before: [String], after: [String])?

        public init() {}

        public static func == (left: Entry, right: Entry) -> Bool {
            left.learned == right.learned && left.scores == right.scores && left.proposals == right.proposals
                && left.notes?.before == right.notes?.before && left.notes?.after == right.notes?.after
        }
    }

    public func begin(_ employee: EmployeeRecord, night: Night) throws -> TrainingSession {
        let now = store.now()
        return try store.write { db in
            var session = TrainingSession(
                employeeId: employee.id, role: employee.role, night: night, state: .running, startedAt: now)
            try session.insert(db)
            return session
        }
    }

    /// Their go tonight didn't work out; they keep their place in line.
    public func fail(_ session: TrainingSession) throws {
        var session = session
        session.state = .failed
        session.finishedAt = store.now()
        let row = session
        try store.write { db in try row.update(db) }
    }

    /// It never began: as if nobody had tried.
    public func cancel(_ session: TrainingSession) throws {
        _ = try store.write { db in try session.delete(db) }
    }

    /// The owner puts a person's notes back as they were before a session tidied them.
    public func markReverted(_ session: Int64) throws -> TrainingSession? {
        try store.write { db in
            guard var row = try TrainingSession.fetchOne(db, key: session), !row.notesReverted else { return nil }
            row.notesReverted = true
            try row.update(db)
            return row
        }
    }

    public func finish(_ session: TrainingSession, _ entry: Entry) throws {
        guard let id = session.id else { return }
        let now = store.now()
        var row = session
        row.state = .done
        row.finishedAt = now
        row.learnedJson = TrainingSession.json(entry.learned)
        row.notesBeforeJson = entry.notes.map { TrainingSession.json($0.before) }
        row.notesAfterJson = entry.notes.map { TrainingSession.json($0.after) }
        let done = row
        try store.write { db in
            try done.update(db)
            for var score in entry.scores {
                (score.sessionId, score.createdAt) = (id, now)
                try score.insert(db)
            }
            for var proposal in entry.proposals {
                (proposal.sessionId, proposal.createdAt) = (id, now)
                try proposal.insert(db)
            }
            try db.execute(sql: "DELETE FROM training_hurry WHERE employee_id = ?", arguments: [session.employeeId])
        }
    }

    /// Sessions a quit or a crash cut off. Their people are still in line.
    public func failInterrupted() throws {
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: "UPDATE training_sessions SET state = 'failed', finished_at = ? WHERE state = 'running'",
                arguments: [now])
        }
    }

    /// Everyone's drill scores, oldest first.
    public func scores() throws -> [String: [DrillScore]] {
        let all = try store.read { db in
            try DrillScore.order(Column("created_at"), Column("rowid")).fetchAll(db)
        }
        return Dictionary(grouping: all, by: \.employeeId)
    }

    public static let drillsPerSession = 3
    static let mostDrills = 5

    /// Tonight's drills for one person: the ones done least often, and up to five when there are new ones.
    public func pick(from drills: [Drill], for employee: String) throws -> [Drill] {
        let done = Dictionary(grouping: try scores()[employee] ?? [], by: \.drill).mapValues(\.count)
        let fresh = done.isEmpty ? 0 : drills.filter { done[$0.id] == nil }.count
        let count = min(Self.mostDrills, max(Self.drillsPerSession, fresh))
        return Array(drills.sorted { (done[$0.id] ?? 0, $0.id) < (done[$1.id] ?? 0, $1.id) }.prefix(count))
    }

    // MARK: Proposals

    public func proposals(_ state: CardProposal.State) throws -> [CardProposal] {
        try store.read { db in
            try CardProposal.filter(Column("state") == state.rawValue).order(Column("id")).fetchAll(db)
        }
    }

    public func answer(_ id: Int64, _ state: CardProposal.State, byCEO: Bool = false) throws {
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: """
                    UPDATE card_proposals SET state = ?, answered_at = ?, by_ceo = ? WHERE id = ? AND state = 'pending'
                    """, arguments: [state.rawValue, now, byCEO, id])
        }
    }

    /// The oldest change nobody has judged yet.
    public func unjudged() throws -> CardProposal? {
        try proposals(.pending).first { $0.judgedAt == nil }
    }

    /// `why` says why it waits for the owner; nil when the CEO is about to answer it.
    public func judged(_ id: Int64, ownerWhy why: String?) throws {
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: "UPDATE card_proposals SET judged_at = ?, owner_why = ? WHERE id = ?", arguments: [now, why, id])
        }
    }

    /// The owner took back what the CEO decided: it waits for them now.
    public func reopen(_ id: Int64) throws {
        try store.write { db in
            try db.execute(
                sql: """
                    UPDATE card_proposals SET state = 'pending', answered_at = NULL, by_ceo = 0, drill = NULL,
                      owner_why = 'You overturned the CEO''s decision.' WHERE id = ?
                    """, arguments: [id])
        }
    }

    /// Approved changes that don't have their new drill yet.
    public func changesWithoutDrill() throws -> [CardProposal] {
        try store.read { db in
            try CardProposal.filter(
                Column("state") == CardProposal.State.approved.rawValue && Column("drill") == nil
            ).order(Column("id")).fetchAll(db)
        }
    }

    public func setDrill(_ drill: String, for id: Int64) throws {
        try store.write { db in
            try db.execute(sql: "UPDATE card_proposals SET drill = ? WHERE id = ?", arguments: [drill, id])
        }
    }
}

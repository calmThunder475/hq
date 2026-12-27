import Foundation
import GRDB
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// One line of "Decided by the CEO" (owner change 13).
public struct CEODecision: Sendable, Equatable, Identifiable {
    public let id: Int64
    public let topic: DecisionTopic
    /// The goal it was for; "The office" for hiring and training.
    public let about: String
    public let question: String
    public let options: [String]
    public let choice: String
    public let why: String
    public let rule: String
    public let date: Date
    public let canOverturn: Bool
    public let wasOverturned: Bool
    /// The owner said "next time ask me".
    public let asksNextTime: Bool

    init(_ row: DecisionRecord, goals: [String: String]) {
        id = row.id ?? 0
        topic = row.topic
        about = row.goalId.map { goals[$0] ?? $0 } ?? "The office"
        question = row.question
        options = row.options
        choice = row.choice
        why = row.why
        rule = row.rule
        date = row.createdAt
        canOverturn = row.canOverturn
        wasOverturned = row.overturnedAt != nil
        asksNextTime = row.askedForAt != nil
    }
}

extension Office {
    nonisolated public var decisionRights: DecisionRights { (try? store.decisionRights()) ?? DecisionRights() }
    nonisolated public func setDecisionRights(_ rights: DecisionRights) throws { try store.setDecisionRights(rights) }

    /// What the CEO decided, newest first.
    public func decisions(since: Date = .distantPast) throws -> [CEODecision] {
        let goals = try store.read { db in
            try GoalRecord.fetchAll(db).reduce(into: [:]) { $0[$1.id] = $1.title }
        }
        return try store.decisions(since: since).map { CEODecision($0, goals: goals) }
    }

    private func decision(_ id: Int64) throws -> DecisionRecord? {
        try store.read { db in try DecisionRecord.fetchOne(db, key: id) }
    }

    /// Takes a decision back while its effect hasn't begun. A changed card or handbook can be changed back for as long as
    /// the new words are there.
    public func overturn(_ id: Int64) async throws {
        guard let row = try decision(id), row.canOverturn else { throw OrchestratorError.tooLate }
        if let goal = row.goalId {
            try await owner(of: goal).overturn(id)
            Task { await self.kick(goal) }
            return
        }
        switch row.topic {
        case .temporaryStaff:
            guard let copy = Self.affected(row) else { throw OrchestratorError.tooLate }
            // One write: it can't get its first task in between.
            let now = store.now()
            try store.write { db in
                guard var fresh = try DecisionRecord.fetchOne(db, key: id), fresh.canOverturn else {
                    throw OrchestratorError.tooLate
                }
                fresh.overturnedAt = now
                try fresh.update(db)
                if let role = try EmployeeRecord.fetchOne(db, key: copy)?.role {
                    try WorkloadCheck.card(role, "You took back the CEO's hire. \(row.why).", db, now)
                }
            }
            try company.release(copy, why: "you overturned the CEO")
            await orchestrator.slots.setStaff(try company.byRole())
        case .trainingWording, .trainingRules:
            guard let change = Self.affected(row).flatMap(Int64.init),
                let proposal = try store.read({ db in try CardProposal.fetchOne(db, key: change) })
            else { throw OrchestratorError.tooLate }
            if proposal.state == .approved, try await !rewrite(proposal, proposal.reverted(in:)) {
                throw OrchestratorError.tooLate
            }
            try book.reopen(change)
            try markOverturned(id)
        default: throw OrchestratorError.tooLate
        }
    }

    private static func affected(_ row: DecisionRecord) -> String? {
        (try? JSONDecoder().decode([String].self, from: Data(row.affectsJson.utf8)))?.first
    }

    private func markOverturned(_ id: Int64) throws {
        let now = store.now()
        try store.write { db in
            try db.execute(sql: "UPDATE ceo_decisions SET overturned_at = ? WHERE id = ?", arguments: [now, id])
        }
    }

    /// "Next time ask me": a rule in Settings → Approvals, and a note every run reads.
    public func askNextTime(_ id: Int64) throws {
        guard let row = try decision(id), row.askedForAt == nil else { return }
        var rights = try store.decisionRights()
        rights.ask(.init(topic: row.topic, about: row.question))
        try store.setDecisionRights(rights)
        let notes = MemoryNotes(dataRoot: setup.paths.dataRoot)
        try notes.append(
            ["The owner wants to be asked about this: \(row.question)"], to: notes.precedents,
            title: "Precedents: the owner's earlier calls", redactor: store.redactor)
        let now = store.now()
        try store.write { db in
            try db.execute(sql: "UPDATE ceo_decisions SET asked_for_at = ? WHERE id = ?", arguments: [now, id])
        }
    }

    /// Why a plan waits for the owner, from the plan's own event.
    func approvalReason(_ goal: String) throws -> String? {
        let last = try store.events(goal: goal).last { ["goal.planned", "ceo.overturned"].contains($0.kind) }
        guard let last else { return nil }
        if last.kind == "ceo.overturned" { return "You took back the CEO's start." }
        return Self.payload(last)["why"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// One change that training proposed: the owner's topics wait for the Monday report, the CEO answers the rest.
    func judge(_ change: CardProposal) async throws {
        guard let id = change.id else { return }
        let topic = TrainingJudge.topic(
            before: change.before, after: change.after, handbook: change.target == .handbook ? handbookText : nil)
        guard decisionRights.ceoDecides(topic) else {
            let isRule = topic != .trainingWording
            return try book.judged(id, ownerWhy: isRule ? "\(topic.title)." : "You asked to see these.")
        }
        let place = change.target == .card ? "the \(change.role) card" : "the handbook"
        let words =
            (change.before.isEmpty ? "Add to \(place):\n" : "In \(place), now:\n\(change.before)\n\nNew:\n")
            + "\(change.after)\n\nTheir reason: \(change.why)"
        let folder = setup.paths.scratch.appending(path: "training/judge/change-\(id)", directoryHint: .isDirectory)
        let ruling = try await orchestrator.judge(words, role: change.role, handbook: handbookText, in: folder)
        guard let ruling, let rule = ruling.rule, !rule.isEmpty else {
            return try book.judged(id, ownerWhy: "The CEO wasn't sure.")
        }
        do { try await answer(proposal: id, approve: ruling.approve, byCEO: true) } catch is CardProblem {
            return try book.judged(id, ownerWhy: "The words it changes aren't there any more.")
        }
        try book.judged(id, ownerWhy: nil)
        var row = DecisionRecord(
            topic: topic, question: "Change \(place)? \(change.why)", options: ["Make the change", "Leave it"],
            choice: ruling.approve ? "Made the change: \(change.after)" : "Left it as it is", why: ruling.why,
            rule: rule,
            at: store.now())
        row.affectsJson = DecisionRecord.json([String(id)])
        row.undoJson = "{}"
        let made = row
        try store.write { db in try store.insert(made, db) }
    }
}

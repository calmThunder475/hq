import Foundation
import GRDB
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// HR and the Chief of staff looking at the board: hire where work waits for people, let copies go when it's quiet, and
/// tell the owner when work waits for the cap. Every rule is plain code; only a leaving copy's last words use the CLI.
struct WorkloadCheck: Sendable {
    let company: Company
    let slots: WorkSlots
    let opened: Date
    /// A copy's last turn; false to try again at the next check.
    let farewell: @Sendable (EmployeeRecord) async throws -> Bool

    @discardableResult
    func run() async throws -> [Hiring.Decision] {
        let queue = await slots.queue()
        try company.note(queue)
        var done: [Hiring.Decision] = []
        for decision in try company.decisions(queue, opened: opened) {
            switch decision {
            case .hire(let role, let waiting):
                guard try mayHire(role, waiting: waiting) else { continue }
                let why = "\(waiting) tasks had waited over 10 minutes"
                try hired(try company.hire(role, why: why), why)
                await slots.setStaff(try company.byRole())
            case .release(let id):
                guard try await release(id) else { continue }
            }
            done.append(decision)
        }
        try company.tellAboutCap(await slots.queue())
        return done
    }

    static let hireKind = "hire"
    static let hireYes = "Hire a copy", hireNo = "Not now"
    /// How long "Not now" holds.
    static let quiet: TimeInterval = 3 * 3600

    /// The CEO hires, unless the owner asked to be asked or just took a hire back. Then one card says so.
    private func mayHire(_ role: String, waiting: Int) throws -> Bool {
        let now = company.store.now()
        let mine = Column("kind") == Self.hireKind && Column("task_id") == role
        let last = try company.store.read { db in
            try QuestionRecord.filter(mine).order(Column("rowid").desc).fetchOne(db)
        }
        if let last, last.state == "pending" || now.timeIntervalSince(last.answeredAt ?? now) < Self.quiet {
            return false
        }
        if try company.store.decisionRights().ceoDecides(.temporaryStaff) { return true }
        try company.store.write { db in try Self.card(role, "\(waiting) tasks have waited over 10 minutes.", db, now) }
        return false
    }

    static func card(_ role: String, _ why: String, _ db: Database, _ now: Date) throws {
        let name = role.replacingOccurrences(of: "-", with: " ")
        let options: [JSONValue] = [
            .object(["label": .string(hireYes), "detail": .string("They leave again when it is quiet")]),
            .object(["label": .string(hireNo)]),
        ]
        let count = try QuestionRecord.filter(Column("kind") == hireKind).fetchCount(db)
        try QuestionRecord(
            id: "q-office-hire-\(count + 1)", sessionId: "", goalId: CapAdvice.goal, taskId: role,
            question: "Hire a temporary \(name)? \(why)", optionsJson: JSONValue.array(options).encodedString,
            recommended: hireYes, kind: hireKind, createdAt: now
        ).insert(db)
    }

    /// The copy can be sent away again until it has its first task.
    private func hired(_ copy: EmployeeRecord, _ why: String) throws {
        try record("Hire another \(copy.name)?", [Self.hireYes, Self.hireNo], "Hired \(copy.name)", why) { row in
            row.affectsJson = DecisionRecord.json([copy.id])
            row.undoJson = "{}"
        }
    }

    private func record(
        _ question: String, _ options: [String], _ choice: String, _ why: String,
        _ change: (inout DecisionRecord) -> Void = { _ in }
    ) throws {
        var row = DecisionRecord(
            topic: .temporaryStaff, question: question, options: options, choice: choice, why: why,
            rule: "Copies come and go with the work, within the limits per role and for the company",
            at: company.store.now())
        change(&row)
        let done = row
        try company.store.write { db in try company.store.insert(done, db) }
    }

    /// Off the list first, so nothing new reaches it while it says goodbye.
    private func release(_ id: String) async throws -> Bool {
        guard let person = try company.staff().first(where: { $0.id == id }) else { return false }
        var others = try company.byRole()
        others[person.role]?.removeAll { $0 == id }
        await slots.setStaff(others)
        let said = (try? await farewell(person)) ?? true
        if said {
            let why = "its role had nothing waiting for 30 minutes"
            try company.release(id, why: why)
            // It has said goodbye already, so this has taken effect.
            try record("Let \(person.name) go?", ["Let them go", "Keep them"], "Let \(person.name) go", why)
        }
        await slots.setStaff(try company.byRole())
        return said
    }
}

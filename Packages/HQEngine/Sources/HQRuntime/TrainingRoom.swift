import Foundation
import HQAdapters
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// One night's training, a step at a time: only in the night shift, only when no goal needs the slots, within the
/// budget, and never close to the usage limit.
struct TrainingRoom: Sendable {
    enum Step: Sendable, Equatable {
        case outside, finished
        case short(TrainingNight.Short)
        case trained(String), failed(String), drafted(Int64), judged(Int64)

        /// Worth another step at once.
        var goesOn: Bool {
            switch self {
            case .trained, .failed, .drafted, .judged: true
            case .outside, .finished, .short: false
            }
        }
    }

    let book: TrainingBook
    let company: Company
    let paths: HQPaths
    let staff: StaffLibrary
    let shift: NightShift
    let calendar: Calendar
    let slots: WorkSlots
    let redactor: Redactor
    /// The versions of the tools on this Mac.
    var versions: @Sendable () async -> [String: String] = { [:] }
    var nearLimit: @Sendable () -> Bool = { false }
    let train: @Sendable (TrainingBrief) async throws -> TrainingEnd
    /// The CEO answers a change, or it is kept for the owner.
    var judge: @Sendable (CardProposal) async throws -> Void = { _ in }
    var draft: @Sendable (CardProposal, _ lead: String, URL) async throws -> HQDrill? = { _, _, _ in nil }

    var drills: URL { paths.dataRoot.appending(path: "Staff/drills", directoryHint: .isDirectory) }
    var notes: MemoryNotes { MemoryNotes(dataRoot: paths.dataRoot) }
    var sources: TrainingSources {
        TrainingSources((try? String(contentsOf: drills.appending(path: "sources.yml"), encoding: .utf8)) ?? "")
    }

    func step() async throws -> Step {
        guard let night = shift.night(at: book.store.now(), calendar) else { return .outside }
        if try !book.hasBegun(night) {
            try book.see(await versions(), users: users)
            try book.note(night)
        }
        let queue = await slots.queue()
        guard queue.waiting.isEmpty, queue.seated.isEmpty else { return try short(night, .work) }
        guard !nearLimit() else { return try short(night, .limit) }
        if let change = try book.unjudged(), let id = change.id { return try await judge(change, id, night) }
        if let change = try book.changesWithoutDrill().first, let id = change.id {
            guard try book.canAffordSession() else { return try short(night, .budget) }
            try await write(change, id, night)
            return .drafted(id)
        }
        guard let person = try book.waiting(on: night).first else {
            try book.note(night)
            return .finished
        }
        guard try book.canAffordSession() else { return try short(night, .budget) }
        return try await train(person, night)
    }

    /// Nobody answered: it is the owner's then, so a night never asks the same thing twice.
    private func judge(_ change: CardProposal, _ id: Int64, _ night: Night) async throws -> Step {
        guard try book.canAffordSession() else { return try short(night, .budget) }
        try await judge(change)
        if try book.unjudged()?.id == id { try book.judged(id, ownerWhy: "The CEO couldn't answer it.") }
        return .judged(id)
    }

    /// Who uses each tool. gstack's users are the cards that name one of its skills.
    private var users: [String: Set<String>] {
        var users = sources.roles
        users["gstack", default: []].formUnion(staff.cards.values.filter { !$0.skills.isEmpty }.map(\.role))
        return users
    }

    private func short(_ night: Night, _ why: TrainingNight.Short) throws -> Step {
        guard try !book.waiting(on: night).isEmpty else { return .finished }
        try book.note(night, short: why)
        return .short(why)
    }

    private func folder(_ night: Night, _ name: String) -> URL {
        paths.scratch.appending(path: "training/\(night)/\(name)", directoryHint: .isDirectory)
    }

    private func train(_ person: EmployeeRecord, _ night: Night) async throws -> Step {
        let session = try book.begin(person, night: night)
        guard let card = staff.cards[person.role] else {
            try book.fail(session)
            return .failed(person.id)
        }
        let before = notes.entries(notes.role(person.role))
        let drills = try book.pick(
            from: Drill.all(in: drills.appending(path: person.role, directoryHint: .isDirectory)), for: person.id)
        let brief = TrainingBrief(
            employee: person.id, role: person.role, lead: card.lead, night: night.description,
            folder: folder(night, person.id), drills: drills, notes: before, card: card.body,
            handbook: staff.handbook, sites: sources.domains(for: person.role))
        let end: TrainingEnd
        do { end = try await train(brief) } catch {
            try book.fail(session)
            throw error
        }
        switch end {
        case .notNow:
            try book.cancel(session)
            return .outside
        case .limited:
            try book.cancel(session)
            return try short(night, .limit)
        case .failed:
            try book.fail(session)
            return .failed(person.id)
        case .done(let learned, let scores):
            var entry = TrainingBook.Entry()
            entry.learned = learned.learned.prefix(8).map(redactor.redact)
            entry.notes = try tidy(person.role, before, learned.notes)
            entry.scores = Self.scores(scores, drills, person.id)
            entry.proposals = proposals(learned.proposals, card: card)
            try book.finish(session, entry)
            return .trained(person.id)
        }
    }

    /// Every drill gets a score: the lead's, held between 0 and 10, or 0 when the lead gave none.
    static func scores(_ given: HQScores, _ drills: [Drill], _ employee: String) -> [DrillScore] {
        drills.map { drill in
            let found = given.scores.first { $0.drill == drill.id }
            return DrillScore(
                sessionId: 0, employeeId: employee, drill: drill.id, title: drill.title,
                score: min(max(found?.score ?? 0, 0), 10), why: found?.why ?? "The lead gave no score.",
                createdAt: .distantPast)
        }
    }

    /// HQ writes the tidied notes. An empty list for someone who had notes is a mistake, never a wish.
    private func tidy(_ role: String, _ before: [String], _ after: [String]?) throws -> (
        before: [String], after: [String]
    )? {
        guard let after, !after.isEmpty, after != before else { return nil }
        let file = notes.role(role)
        try notes.replace(before, with: after, in: file, title: "Notes: \(role)", redactor: redactor)
        return (before, notes.entries(file))
    }

    /// At most two, each one checked against the text it changes. A card's front matter (permissions, tools, lead) is the
    /// owner's alone.
    private func proposals(_ given: [HQTraining.Proposal], card: RoleCard) -> [CardProposal] {
        given.compactMap { change -> CardProposal? in
            guard let target = CardProposal.Target(rawValue: change.target), change.before != change.after else {
                return nil
            }
            let proposal = CardProposal(
                sessionId: 0, role: card.role, target: target, before: change.before,
                after: redactor.redact(change.after), why: redactor.redact(change.why), createdAt: .distantPast)
            let text = target == .card ? card.body : staff.handbook
            guard let new = proposal.applied(to: text), !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return proposal
        }.prefix(2).map(\.self)
    }

    private func write(_ change: CardProposal, _ id: Int64, _ night: Night) async throws {
        let lead = staff.cards[change.role]?.lead ?? "ceo"
        let made = try await draft(change, lead, folder(night, "new-drill-\(id)"))
        let name = "change-\(id)"
        guard let made,
            let drill = Drill(
                id: name,
                markdown: Drill(
                    id: name, title: made.title, task: made.task, fixture: made.fixture, rubric: made.rubric
                ).markdown)
        else { return try book.setDrill("", for: id) }
        let folder = drills.appending(path: change.role, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try redactor.redact(drill.markdown).write(
            to: folder.appending(path: name + ".md"), atomically: true, encoding: .utf8)
        try book.setDrill(drill.title, for: id)
    }
}

import Foundation
import HQAdapters
import HQCanary
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// The night shift and training, for the app.
extension Office {
    static let nightKey = "night.shift"

    nonisolated public var nightShift: NightShift {
        (try? store.setting(NightShift.self, Self.nightKey)) ?? NightShift()
    }
    nonisolated public func setNightShift(_ shift: NightShift) throws { try store.setSetting(shift, Self.nightKey) }

    /// Settings → Night shift → Everyone trains every N days.
    nonisolated public var trainingDays: Int { book.days }
    nonisolated public func setTrainingDays(_ days: Int) throws { try book.setDays(days) }

    /// Training starts by itself in the night shift and stops when its group is done. One session at a time.
    func trainIfNight() {
        guard training == nil, brains.works(.claudeCode), let night = nightShift.night(at: store.now(), setup.calendar),
            trainingHeld != night
        else { return }
        let room = trainingRoom()
        training = Task { [weak self] in
            while !Task.isCancelled, (try? await room.step())?.goesOn == true {
                guard await self?.trainingHeld != night else { break }
            }
            await self?.trainingEnded()
        }
    }

    func trainingEnded() { training = nil }

    /// Pause everyone and Emergency stop end tonight's training too.
    func holdTraining() { trainingHeld = nightShift.night(at: store.now(), setup.calendar) }

    func trainingRoom() -> TrainingRoom {
        let (orchestrator, router, setup, cards) = (orchestrator, router, setup, staff)
        let gstack = checks.first { $0.kind == .gstack && $0.passed }?.detail
        return TrainingRoom(
            book: book, company: company, paths: setup.paths, staff: cards, shift: nightShift,
            calendar: setup.calendar, slots: orchestrator.slots, redactor: store.redactor,
            versions: {
                var versions = await Task.detached { setup.toolVersions() }.value
                versions["gstack"] = gstack
                return versions
            },
            nearLimit: { router.nearLimit },
            train: { try await orchestrator.train($0) },
            judge: { [weak self] in try await self?.judge($0) },
            draft: { change, lead, folder in
                let words =
                    change.before.isEmpty
                    ? "Added:\n\(change.after)" : "Before:\n\(change.before)\n\nAfter:\n\(change.after)"
                return try await orchestrator.draftDrill(
                    for: words + "\n\nWhy: \(change.why)", role: change.role, lead: lead, in: folder)
            })
    }

    func openTrainingReport() throws {
        let shift = nightShift
        try book.openReportIfDue(minutes: shift.isOn ? shift.end : NightShift().end, setup.calendar)
    }

    public func trainingReport() throws -> TrainingReport? { try book.report(setup.calendar) }

    public func closeTrainingReport() throws { try book.closeReport() }

    /// One change from the report. An approved one is made at once, in the file as it is now.
    public func answer(proposal id: Int64, approve: Bool, byCEO: Bool = false) async throws {
        guard let change = try book.proposals(.pending).first(where: { $0.id == id }) else { return }
        guard approve else { return try book.answer(id, .rejected, byCEO: byCEO) }
        let gone = CardProblem(lines: ["The words it changes aren't there any more, so nothing was changed."])
        guard try await rewrite(change, change.applied(to:)) else { throw gone }
        try book.answer(id, .approved, byCEO: byCEO)
    }

    /// Changes the words a proposal is about, in the handbook or below a card's front matter. False when they aren't
    /// there any more.
    func rewrite(_ change: CardProposal, _ edit: (String) -> String?) async throws -> Bool {
        switch change.target {
        case .handbook:
            guard let new = edit(handbookText) else { return false }
            try await saveHandbook(new)
        case .card:
            guard let card = staff.cards[change.role], let body = edit(card.body) else { return false }
            let text = try cardText(change.role)
            guard let range = text.range(of: card.body, options: .backwards) else { return false }
            try await saveCard(change.role, text.replacingCharacters(in: range, with: body))
        }
        return true
    }

    /// Puts back the notes a session tidied; lessons written since then stay.
    public func revertNotes(session id: Int64) throws {
        guard let session = try book.markReverted(id), let before = session.notesBefore, let after = session.notesAfter
        else { return }
        let notes = MemoryNotes(dataRoot: setup.paths.dataRoot)
        try notes.replace(
            after, with: before, in: notes.role(session.role), title: "Notes: \(session.role)",
            redactor: store.redactor)
    }
}

/// The versions of the developer tools on this Mac, read without starting an installer.
public enum ToolVersions {
    public static func read() -> [String: String] {
        var found: [String: String] = [:]
        if Command.output("/usr/bin/xcode-select", ["-p"]) != nil {
            found["swift"] = Command.output("/usr/bin/xcrun", ["swift", "--version"]).flatMap(first)
        }
        for path in ["/opt/homebrew/bin/node", "/usr/local/bin/node"]
        where FileManager.default.isExecutableFile(atPath: path) {
            found["node"] = Command.output(path, ["--version"]).flatMap(first)
            break
        }
        return found
    }

    static func first(_ text: String) -> String? {
        text.split(separator: "\n").first.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

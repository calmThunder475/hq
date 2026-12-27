import HQGit
import HQRuntime
import Observation
import SwiftUI

/// What the inspector shows about the chosen employee. It is read only while someone is chosen on the Office page.
@MainActor @Observable
final class InspectorModel {
    enum Page: String, CaseIterable, Identifiable {
        case now = "Now"
        case watch = "Watch"
        case history = "History"
        var id: String { rawValue }
    }

    var page = Page.now
    /// Stays open with nobody chosen (View → Show inspector).
    var isPinned = false
    private(set) var employee: String?
    var now: EmployeeNow?
    /// Their work has been looked up; until then nothing is said about it.
    var isRead = false
    var files: [FileStat] = []
    var history: [HistoryEntry] = []
    var hasMore = false
    var search = ""
    var kind: HistoryEntry.Kind?
    /// What the owner began to write, for each person.
    var drafts: [String: String] = [:]
    /// Why the last message, Pause or Stop didn't work.
    var problem: String?
    /// The piece of work that is being replayed.
    var replaying: HistoryEntry?
    @ObservationIgnored private var filesRead = Date.distantPast

    /// Git is asked every few seconds at most, however often the rest is read.
    static let filesEvery: TimeInterval = 6

    /// The office's `backend_developer` is the staff's `backend-developer`.
    static func staffID(_ worker: String) -> String { worker.replacingOccurrences(of: "_", with: "-") }

    func choose(_ worker: String?) {
        let next = worker.map(Self.staffID)
        guard next != employee else { return }
        employee = next
        (now, files, history, hasMore, problem) = (nil, [], [], false, nil)
        (search, kind, filesRead, isRead) = ("", nil, .distantPast, false)
    }

    func pull(_ office: Office) async {
        guard let employee else { return }
        let found = try? await office.now(of: employee)
        guard employee == self.employee else { return }
        if found?.task.id != now?.task.id || found?.goal != now?.goal { (files, filesRead) = ([], .distantPast) }
        if now != found { now = found }
        if !isRead { isRead = true }
        if let found, !found.isOver, Date().timeIntervalSince(filesRead) >= Self.filesEvery {
            filesRead = Date()
            let changed = await office.changes(goal: found.goal, task: found.task.id)
            if employee == self.employee, changed != files { files = changed }
        }
    }

    func readHistory(_ office: Office, more: Bool = false) async {
        guard let employee else { return }
        let (words, wanted) = (search, kind)
        let next = try? await office.history(
            of: employee, matching: words, kind: wanted, before: more ? history.last?.date : nil)
        guard let next, employee == self.employee, words == search, wanted == kind else { return }
        history = more ? history + next.filter { new in !history.contains { $0.id == new.id } } : next
        hasMore = next.count == Office.historyPage
    }
}

extension AppModel {
    func pullInspector(_ office: Office) async {
        inspector.choose(hall.selected)
        guard section == .office else { return }
        await inspector.pull(office)
    }

    func readHistory(more: Bool = false) async {
        guard let office else { return }
        await inspector.readHistory(office, more: more)
    }

    /// The owner's words for whoever has the inspector's task.
    func send(_ words: String, about now: EmployeeNow) {
        guard let employee = inspector.employee else { return }
        act(on: now) { [inspector] office in
            try await office.send(words, goal: now.goal, task: now.task.id)
            inspector.drafts[employee] = nil
        }
    }

    func pause(_ now: EmployeeNow) {
        act(on: now) { try await $0.pause(goal: now.goal, task: now.task.id) }
    }

    func resume(_ now: EmployeeNow) {
        act(on: now) { try await $0.resume(goal: now.goal, task: now.task.id) }
    }

    func stop(_ now: EmployeeNow) {
        act(on: now) { try await $0.stop(goal: now.goal, task: now.task.id) }
    }

    private func act(on now: EmployeeNow, _ action: @escaping @MainActor (Office) async throws -> Void) {
        guard let office else { return }
        inspector.problem = nil
        Task {
            do { try await action(office) } catch { inspector.problem = "\(error)" }
            await pull(office)
        }
    }

    /// The first nine desks answer to ⌥⌘1 to ⌥⌘9.
    var deskKeys: [(id: String, name: String)] {
        guard let building else { return [] }
        let workers = building.staffedZones.flatMap { building.seats[$0] ?? [] }.compactMap {
            $0.flatMap { building.workers[$0] }
        }
        return workers.prefix(9).map { ($0.id, OfficeWords.name(of: $0, in: names)) }
    }

    func choose(_ worker: String) {
        section = .office
        hall.choose(worker)
        guard let office else { return inspector.choose(worker) }
        Task { await pullInspector(office) }
    }
}

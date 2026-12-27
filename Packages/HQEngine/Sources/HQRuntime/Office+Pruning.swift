import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// Settings → General → History: how long HQ keeps what happened in a finished goal.
public enum HistoryKeep: Int, Sendable, Codable, CaseIterable {
    case threeMonths = 3
    case sixMonths = 6
    case year = 12
    case twoYears = 24
    case forever = 0

    public var title: String {
        switch self {
        case .threeMonths: "3 months"
        case .sixMonths: "6 months"
        case .year: "1 year"
        case .twoYears: "2 years"
        case .forever: "Forever"
        }
    }
}

extension Office {
    static let historyKeepKey = "history.keep"
    static let historyLookKey = "history.look"

    nonisolated public var historyKeep: HistoryKeep {
        (try? store.setting(HistoryKeep.self, Self.historyKeepKey)) ?? .year
    }

    nonisolated public func setHistoryKeep(_ keep: HistoryKeep) throws {
        try store.setSetting(keep, Self.historyKeepKey)
    }

    /// Once a day: HQ checks itself every ten minutes, and history grows old slowly.
    func tidyHistory() async {
        let now = setup.clock.now()
        if let last = try? store.setting(Date.self, Self.historyLookKey), setup.calendar.isDate(last, inSameDayAs: now)
        {
            return
        }
        try? store.setSetting(now, Self.historyLookKey)
        do {
            try await pruneHistory()
            historyNotice = nil
        } catch {
            historyNotice = OwnerNotice(
                id: "history", text: "Old history couldn't be moved to the Trash, so HQ kept it: \(error)")
        }
    }

    /// Moves the history of goals that ended too long ago to the Trash. Their Reports, files and usage stay.
    @discardableResult
    public func pruneHistory() async throws -> [String] {
        let keep = historyKeep
        guard keep != .forever,
            let oldest = setup.calendar.date(byAdding: .month, value: -keep.rawValue, to: setup.clock.now())
        else { return [] }
        let old = try store.goals(endedBefore: oldest).map(\.id)
        for goal in old {
            let store = store, git = git, files = try historyFiles(of: goal)
            // Moving many logs can take a while, and never holds up the office.
            try await Task.detached { try git.trashHistory(of: goal, records: store.export(goal: goal), files: files) }
                .value
            try store.prune(PrunedGoal(goalId: goal, prunedAt: setup.clock.now()))
        }
        return old
    }

    /// The logs and meeting notes of a goal.
    private func historyFiles(of goal: String) throws -> [URL] {
        let logs = setup.paths.logs, notes = setup.paths.dataRoot.appending(path: "meetings")
        return try store.read { db in
            let errors = try SessionRecord.filter(Column("goal_id") == goal).fetchAll(db)
                .compactMap(\.cliSessionId).map { logs.appending(path: "\($0).stderr") }
            let meetings = try EventRecord.filter(
                Column("goal_id") == goal && ["meeting.started", "meeting.held"].contains(Column("kind"))
            ).fetchAll(db).compactMap { Self.payload($0)["transcript"]?.stringValue }
                .map { URL(filePath: $0).standardizedFileURL }
                .filter { $0.path.hasPrefix(notes.standardizedFileURL.path + "/") }
            return [logs.appending(path: "sessions/\(goal)", directoryHint: .isDirectory)]
                + Set(errors + meetings).sorted { $0.path < $1.path }
        }
    }
}

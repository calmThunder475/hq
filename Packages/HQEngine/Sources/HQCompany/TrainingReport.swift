import Foundation
import GRDB
import HQModel
import HQStore

/// Monday's Training report: what happened since the last one. A new one appears once a week, and only when somebody
/// trained.
public struct TrainingReport: Sendable, Equatable, Identifiable {
    public struct Line: Sendable, Equatable, Identifiable {
        public let session: TrainingSession
        public let name: String
        public let scores: [DrillScore]
        public var id: Int64 { session.id ?? 0 }
    }

    public let id: String
    public let since: Date?
    public let until: Date
    public let lines: [Line]
    /// Every change that still waits for the owner, older weeks' included.
    public let proposals: [CardProposal]
    /// Changes the CEO answered in this time.
    public let byCEO: [CardProposal]
    /// Changes the owner approved whose new drill was written in this time.
    public let newDrills: [CardProposal]
    public let nights: [TrainingNight]
    public let overdue: Int

    /// Why the rota is behind, if it is.
    public var behind: String? {
        let shorts = Dictionary(grouping: nights.compactMap(\.short)) { $0 }.mapValues(\.count)
        func times(_ count: Int) -> String { count == 1 ? "1 night" : "\(count) nights" }
        var why: [String] = []
        if let count = shorts[.budget] { why.append("\(times(count)) reached training's tenth of the week's usage") }
        if let count = shorts[.limit] { why.append("\(times(count)) came close to your usage limit") }
        if let count = shorts[.work] { why.append("\(times(count)) had goals to work on") }
        guard overdue > 0 || !why.isEmpty else { return nil }
        let people =
            overdue == 0
            ? "Nobody is behind" : overdue == 1 ? "1 person is behind" : "\(overdue) people are behind"
        let reasons = why.isEmpty ? "" : ": " + why.joined(separator: ", ")
        return people + reasons + ". Nobody is skipped; they train on the next nights."
    }
}

extension TrainingBook {
    static let closedKey = "training.report.closed"
    static let openKey = "training.report.open"

    struct Window: Codable, Equatable {
        var since: Date?
        var until: Date
    }

    /// The latest Monday at `minutes` after midnight that has passed.
    static func monday(before now: Date, minutes: Int, _ calendar: Calendar) -> Date? {
        var parts = DateComponents()
        (parts.weekday, parts.hour, parts.minute) = (2, minutes / 60, minutes % 60)
        return calendar.nextDate(
            after: now.addingTimeInterval(1), matching: parts, matchingPolicy: .nextTime, direction: .backward)
    }

    /// Opens Monday's report when it is due: the first look after Monday morning, however late the Mac woke up. An
    /// unread one stays open and grows.
    public func openReportIfDue(minutes: Int, _ calendar: Calendar) throws {
        guard let monday = Self.monday(before: store.now(), minutes: minutes, calendar) else { return }
        let open = try store.setting(Window.self, Self.openKey)
        let closed = try store.setting(Window.self, Self.closedKey)
        guard monday > open?.until ?? closed?.until ?? .distantPast else { return }
        let since = open == nil ? closed?.until : open?.since
        let hasNews = try store.read { db in
            try TrainingSession.filter(
                Column("state") == TrainingSession.State.done.rawValue
                    && Column("finished_at") > (since ?? .distantPast) && Column("finished_at") <= monday
            ).fetchCount(db) > 0
        }
        guard hasNews else { return }
        try store.setSetting(Window(since: since, until: monday), Self.openKey)
    }

    public func report(_ calendar: Calendar) throws -> TrainingReport? {
        guard let window = try store.setting(Window.self, Self.openKey) else { return nil }
        let since = window.since ?? .distantPast
        let overdue = try overdue(on: Night(window.until, calendar))
        let scores = Dictionary(grouping: try scores().values.joined(), by: \.sessionId)
        return try store.read { db in
            let names = try EmployeeRecord.fetchAll(db).reduce(into: [:]) { $0[$1.id] = $1.name }
            let sessions = try TrainingSession.filter(
                Column("state") == TrainingSession.State.done.rawValue && Column("finished_at") > since
                    && Column("finished_at") <= window.until
            ).order(Column("finished_at")).fetchAll(db)
            let pending = try CardProposal.filter(Column("state") == CardProposal.State.pending.rawValue)
                .order(Column("id")).fetchAll(db)
            let answered = try CardProposal.filter(Column("by_ceo") && Column("answered_at") > since)
                .order(Column("id")).fetchAll(db)
            let drilled = try CardProposal.filter(Column("drill") != nil && Column("answered_at") > since)
                .order(Column("id")).fetchAll(db)
            let nights = try TrainingNight.filter(
                Column("night") >= Night(since, calendar).day && Column("night") <= Night(window.until, calendar).day
            ).fetchAll(db)
            return TrainingReport(
                id: "training-\(Night(window.until, calendar))", since: window.since, until: window.until,
                lines: sessions.map { session in
                    TrainingReport.Line(
                        session: session, name: names[session.employeeId] ?? session.employeeId,
                        scores: scores[session.id ?? 0] ?? [])
                }, proposals: pending, byCEO: answered, newDrills: drilled, nights: nights, overdue: overdue)
        }
    }

    /// The owner has read it. Changes still without an answer come back in the next one.
    public func closeReport() throws {
        guard let window = try store.setting(Window.self, Self.openKey) else { return }
        try store.setSetting(window, Self.closedKey)
        try store.write { db in
            try db.execute(sql: "DELETE FROM settings WHERE key = ?", arguments: [Self.openKey])
        }
    }

    /// The report that waits, for the Inbox's list.
    public static func waitingReport(_ db: Database) throws -> Bool {
        try String.fetchOne(db, sql: "SELECT value FROM settings WHERE key = ?", arguments: [openKey]) != nil
    }
}

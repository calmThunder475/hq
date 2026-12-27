import Foundation
import GRDB
import HQAdapters
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// One piece of work in an employee's History: a task, a review, a meeting or a training session.
public struct HistoryEntry: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable { case work, review, test, meeting, planning, training }
    public var id: String
    public var kind: Kind
    public var date: Date
    /// Working time, all runs together.
    public var seconds: TimeInterval
    public var goal: String
    public var goalTitle: String
    public var project: String
    public var task: String
    public var title: String
    public var tokens: Int
    /// The last check of this task: nil when there was none.
    public var passed: Bool?
    public var hasReport = false
    /// Documents and meeting notes it left, as files.
    public var documents: [URL] = []
}

extension Office {
    public static let historyPage = 40

    /// An employee's work, newest first, one page at a time (O7). `before` is the last row's date.
    /// `matching` looks in the titles of the task and the goal and in the project's name.
    public func history(
        of employee: String, matching words: String = "", kind: HistoryEntry.Kind? = nil, before: Date? = nil
    ) throws -> [HistoryEntry] {
        let home = setup.paths, words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        let purposes = Set(RunPurpose.allCases.map(\.rawValue).filter { kind == nil || Self.historyKind($0) == kind })
        return try store.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT s.goal_id, s.task_id, s.purpose, MAX(s.started_at) AS last FROM sessions s
                    LEFT JOIN goals g ON g.id = s.goal_id
                    LEFT JOIN tasks t ON t.goal_id = s.goal_id AND t.id = s.task_id
                    WHERE s.employee_id = ? AND s.purpose IN (\(purposes.map { "'\($0)'" }.joined(separator: ", ")))
                        AND (? = '' OR instr(lower(coalesce(t.title, '') || char(10) || coalesce(g.title, '')
                            || char(10) || coalesce(g.project, '')), lower(?)) > 0)
                    GROUP BY s.goal_id, s.task_id, s.purpose
                    HAVING ? IS NULL OR last < ? ORDER BY last DESC LIMIT ?
                    """, arguments: [employee, words, words, before, before, Self.historyPage])
            return try rows.compactMap { row in
                try Self.entry(row["goal_id"], row["task_id"], row["purpose"], by: employee, paths: home, db)
            }
        }
    }

    // One row's facts, each read by its own index.
    // swiftlint:disable:next function_parameter_count
    private static func entry(
        _ goalID: String, _ task: String, _ purpose: String, by employee: String, paths: HQPaths, _ db: Database
    ) throws -> HistoryEntry? {
        let mine = Column("goal_id") == goalID && Column("task_id") == task
        let runs = try SessionRecord.filter(
            mine && Column("employee_id") == employee && Column("purpose") == purpose
        ).fetchAll(db)
        guard let last = runs.map(\.startedAt).max() else { return nil }
        let goal = try GoalRecord.fetchOne(db, key: goalID)
        let record = try TaskRecord.fetchOne(db, key: ["goal_id": goalID, "id": task])
        let kind = historyKind(purpose)
        let marks = runs.map { _ in "?" }.joined(separator: ", ")
        let tokens = try Int.fetchOne(
            db,
            sql: """
                SELECT SUM(input_tokens + output_tokens + cache_write_tokens + cache_read_tokens) FROM usage
                WHERE goal_id = ? AND session_id IN (\(marks))
                """, arguments: StatementArguments([goalID] + runs.map(\.id)))
        var entry = HistoryEntry(
            id: "\(goalID)/\(task)/\(purpose)", kind: kind, date: last,
            seconds: runs.reduce(0) { $0 + max(($1.endedAt ?? $1.startedAt).timeIntervalSince($1.startedAt), 0) },
            goal: goalID, goalTitle: goal?.title ?? "", project: goal?.project ?? "", task: task,
            title: title(kind, record, goal: goal), tokens: tokens ?? 0)
        entry.hasReport = goal?.reportJson != nil
        if kind != .meeting, kind != .planning, kind != .training {
            entry.passed = try EventRecord.filter(mine && Column("kind") == "verdict").order(Column("seq").desc)
                .fetchOne(db).flatMap { payload($0)["pass"]?.boolValue }
        }
        entry.documents = try documents(kind, record, goalID, task, paths: paths, db)
        return entry
    }

    static func historyKind(_ purpose: String) -> HistoryEntry.Kind {
        switch RunPurpose(rawValue: purpose) {
        case .plan: .planning
        case .review: .review
        case .qa: .test
        case .meeting: .meeting
        case .training: .training
        default: .work
        }
    }

    private static func title(_ kind: HistoryEntry.Kind, _ task: TaskRecord?, goal: GoalRecord?) -> String {
        switch kind {
        case .planning: "Planned \u{201C}\(goal?.title ?? "a goal")\u{201D}"
        case .review: "Reviewed \u{201C}\(task?.title ?? "a task")\u{201D}"
        case .test: "Tested \u{201C}\(task?.title ?? "a task")\u{201D}"
        case .meeting: "Meeting about \u{201C}\(task?.title ?? "a task")\u{201D}"
        case .training: "Training"
        case .work: task?.title ?? "A task that is no longer in the plan"
        }
    }

    // The task's `docs/` files that are still there, and the notes of its meetings.
    // swiftlint:disable:next function_parameter_count
    private static func documents(
        _ kind: HistoryEntry.Kind, _ record: TaskRecord?, _ goal: String, _ task: String, paths: HQPaths, _ db: Database
    ) throws -> [URL] {
        if kind == .meeting {
            return try EventRecord.filter(
                Column("goal_id") == goal && Column("task_id") == task && Column("kind") == "meeting.held"
            ).order(Column("seq")).fetchAll(db).compactMap { payload($0)["transcript"]?.stringValue }
                .map { URL(filePath: $0) }
        }
        guard kind == .work, record != nil, let json = try GoalRecord.fetchOne(db, key: goal)?.planJson,
            let plan = try? JSONDecoder().decode(Plan.self, from: Data(json.utf8)),
            let mine = plan.tasks.first(where: { $0.id == task })
        else { return [] }
        return mine.doneWhen.compactMap { item in
            guard case .file(let file) = item, file.hasPrefix("docs/") else { return nil }
            let url = paths.scratch.appending(path: goal).appending(path: file)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }
}

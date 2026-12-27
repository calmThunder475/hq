import Foundation
import GRDB
import HQModel
import HQStore

/// What the hiring rules need from the records.
extension Company {
    /// Who has each role, permanent employees first: what the working slots go by.
    public func byRole() throws -> [String: [String]] {
        Dictionary(grouping: try staff(), by: \.role).mapValues { $0.map(\.id) }
    }

    /// Employees with a task that isn't finished, in a goal that is still going.
    func unfinished() throws -> Set<String> {
        try store.read { db in
            Set(
                try String.fetchAll(
                    db,
                    sql: """
                        SELECT DISTINCT tasks.employee_id FROM tasks JOIN goals ON goals.id = tasks.goal_id
                        WHERE tasks.employee_id IS NOT NULL AND tasks.finished_at IS NULL
                        AND goals.state NOT IN ('merged', 'discarded', 'failed', 'ready_to_merge')
                        """))
        }
    }

    /// What HR does now.
    public func decisions(_ queue: WorkQueue, opened: Date) throws -> [Hiring.Decision] {
        Hiring.decide(queue, staff: try staff(), unfinished: try unfinished(), opened: opened, now: store.now())
    }

    /// The median time and tokens of each role's finished tasks.
    public func taskHistory() throws -> CapAdvice.History {
        struct Finished: Sendable {
            let role: String, seconds: Double, tokens: Int
        }
        let rows = try store.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT tasks.role AS role, tasks.finished_at - MIN(sessions.started_at) AS seconds,
                        (SELECT SUM(input_tokens + output_tokens + cache_write_tokens) FROM usage
                         JOIN sessions AS own ON own.id = usage.session_id
                         WHERE own.goal_id = tasks.goal_id AND own.task_id = tasks.id) AS tokens
                    FROM tasks JOIN sessions ON sessions.goal_id = tasks.goal_id AND sessions.task_id = tasks.id
                    WHERE tasks.state = 'done' AND tasks.finished_at IS NOT NULL
                    GROUP BY tasks.goal_id, tasks.id
                    """
            ).map { row in
                Finished(role: row["role"], seconds: row["seconds"] ?? 0, tokens: row["tokens"] ?? 0)
            }
        }
        let roles = Dictionary(grouping: rows, by: \.role)
        return CapAdvice.History(
            seconds: roles.mapValues { Self.median($0.map(\.seconds)) },
            tokens: roles.mapValues { Self.median($0.map(\.tokens)) })
    }

    static func median<Value: Comparable>(_ values: [Value]) -> Value { values.sorted()[values.count / 2] }

    /// Files the cap card when work queues because of the cap: at most one open, at most every 2 hours, and not again
    /// for a day after "Keep". One that no longer holds is taken back.
    public func tellAboutCap(_ queue: WorkQueue) throws {
        let now = store.now()
        let last = try store.read { db in
            try QuestionRecord.filter(Column("kind") == CapAdvice.kind).order(Column("rowid").desc).fetchOne(db)
        }
        let advice = try CapAdvice.advise(queue, history: taskHistory(), now: now)
        if var open = last, open.state == "pending" {
            guard !queue.waiting.contains(where: \.onlyForSlot) else { return }
            open.state = "closed"
            open.answeredAt = now
            let gone = open
            return try store.write { try gone.update($0) }
        }
        guard let advice else { return }
        if let last {
            let wait: TimeInterval = last.answer?.hasPrefix("Keep") == true ? 24 * 3600 : 2 * 3600
            guard now.timeIntervalSince(last.answeredAt ?? last.createdAt) >= wait,
                now.timeIntervalSince(last.createdAt) >= 2 * 3600
            else { return }
        }
        let options = [HQOption(label: advice.keep), HQOption(label: CapAdvice.later)]
        let json = String(bytes: try JSONEncoder().encode(options), encoding: .utf8) ?? "[]"
        let card = QuestionRecord(
            id: "q-office-cap-\(Int(now.timeIntervalSince1970))", sessionId: "", goalId: CapAdvice.goal, taskId: "cap",
            question: advice.text, optionsJson: json, recommended: advice.keep, kind: CapAdvice.kind, createdAt: now)
        try store.write { try card.insert($0) }
    }

    /// An option as cards store it.
    struct HQOption: Encodable { let label: String }
}

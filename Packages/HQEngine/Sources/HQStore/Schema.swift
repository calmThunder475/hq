import Foundation
import GRDB

/// HQ's database migrations. Each version is applied once, in order, after an online backup of the database
/// passes an integrity check (see `HQStore.open`).
public enum Schema {
    /// The migrations HQ ships, by version name. Tests may append a failing one to exercise the restore path.
    public static func migrations() -> [(String, @Sendable (Database) throws -> Void)] {
        [
            ("v1", v1), ("v2", v2), ("v3", v3), ("v4", v4), ("v5", v5), ("v6", v6), ("v7", v7), ("v8", v8), ("v9", v9),
            ("v10", v10), ("v11", v11), ("v12", v12), ("v13", v13), ("v14", v14), ("v15", v15), ("v16", v16),
            ("v17", v17), ("v18", v18), ("v19", v19),
        ]
    }

    /// v8 (M4, the model router): what each run was routed to and why, and how each kind of work went on its first
    /// try, per role and project.
    @Sendable static func v8(_ db: Database) throws {
        try db.alter(table: "sessions") { table in table.add(column: "route_json", .text) }
        try db.create(table: "route_results") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("goal_id", .text).notNull()
            table.column("task_id", .text).notNull()
            table.column("role", .text).notNull()
            table.column("project", .text).notNull()
            table.column("kind", .text).notNull()
            table.column("tier", .text).notNull()
            table.column("passed", .boolean).notNull()
            table.column("created_at", .double).notNull()
            table.uniqueKey(["goal_id", "task_id"])
        }
        try db.create(index: "route_results_by_work", on: "route_results", columns: ["role", "project", "kind"])
    }

    /// v7 (M4, before the second trial): a short preview of the change a held file call would make.
    @Sendable static func v7(_ db: Database) throws {
        try db.alter(table: "approvals") { table in table.add(column: "preview", .text) }
    }

    /// v6 (M3 network grants): the domains a held network call would need, as a JSON array, so its Inbox card
    /// can offer "Allow network: <domain> for this run" from a fixed list.
    @Sendable static func v6(_ db: Database) throws {
        try db.alter(table: "approvals") { table in table.add(column: "domains", .text) }
    }

    /// v5 (M3 approvals and listener): which rule sent a call to the Inbox and the pattern "Always for this
    /// employee" would grant; when a run's SessionStart handshake arrived, and the SHA-256 of its session token
    /// (the token itself is never stored), so a relaunched listener can keep serving live sessions.
    @Sendable static func v5(_ db: Database) throws {
        try db.alter(table: "approvals") { table in
            table.add(column: "rule_id", .text)
            table.add(column: "pattern", .text)
        }
        try db.alter(table: "sessions") { table in
            table.add(column: "handshake_at", .double)
            table.add(column: "token_hash", .text)
        }
    }

    /// v4 (M2 replay): every task state change is an event, written by the database itself so no code path
    /// can change a state without it. Goal replay compares these sequences.
    @Sendable static func v4(_ db: Database) throws {
        let insert = """
            INSERT INTO events (timestamp, goal_id, task_id, kind, payload)
            VALUES (NEW.updated_at, NEW.goal_id, NEW.id, 'task.state',
                    json_object('state', NEW.state, 'reason', NEW.blocked_reason));
            """
        try db.execute(sql: "CREATE TRIGGER tasks_state_insert AFTER INSERT ON tasks BEGIN \(insert) END")
        try db.execute(
            sql: """
                CREATE TRIGGER tasks_state_update AFTER UPDATE OF state, blocked_reason ON tasks
                WHEN OLD.state IS NOT NEW.state OR OLD.blocked_reason IS NOT NEW.blocked_reason
                BEGIN \(insert) END
                """)
    }

    /// v3 (M2 recovery): when an asleep task wakes, the usage limit's reset or the retry backoff.
    @Sendable static func v3(_ db: Database) throws {
        try db.alter(table: "tasks") { table in table.add(column: "wake_at", .double) }
    }

    /// v2 (M2 orchestrator): the goal's HQ repo and Report, and what a task resumes with.
    @Sendable static func v2(_ db: Database) throws {
        try db.alter(table: "goals") { table in
            table.add(column: "repo_json", .text)
            table.add(column: "report_json", .text)
        }
        try db.alter(table: "tasks") { table in
            // The purpose and note of the run to resume (after an Allow, an answer, a reset or a relaunch).
            table.add(column: "resume_purpose", .text)
            table.add(column: "resume_note", .text)
            // The last review or QA notes, sent back with the next attempt.
            table.add(column: "notes", .text)
        }
        try db.alter(table: "sessions") { table in
            // Attempts count per (task, purpose); a resumed run keeps the attempt of the session it continues.
            table.add(column: "attempt", .integer).notNull().defaults(to: 1)
            table.add(column: "resumed", .boolean).notNull().defaults(to: false)
        }
    }

    // swiftlint:disable:next function_body_length
    @Sendable static func v1(_ db: Database) throws {
        try db.create(table: "goals") { table in
            table.primaryKey("id", .text)
            table.column("title", .text).notNull()
            table.column("prompt", .text).notNull()
            table.column("project", .text).notNull().defaults(to: "default")
            table.column("workspace_kind", .text).notNull()
            table.column("workspace_path", .text)
            table.column("state", .text).notNull()
            table.column("size", .text)
            table.column("plan_json", .text)
            table.column("budget_tool_calls", .integer)
            table.column("budget_tokens", .integer)
            table.column("created_at", .double).notNull()
            table.column("updated_at", .double).notNull()
        }
        try db.create(table: "tasks") { table in
            table.column("goal_id", .text).notNull().references("goals", onDelete: .cascade)
            table.column("id", .text).notNull()
            table.primaryKey(["goal_id", "id"])
            table.column("role", .text).notNull()
            table.column("employee_id", .text)
            table.column("title", .text).notNull()
            table.column("phase", .text).notNull()
            table.column("state", .text).notNull()
            table.column("blocked_reason", .text)
            table.column("detail", .text)
            table.column("review_round", .integer).notNull().defaults(to: 0)
            table.column("attempt", .integer).notNull().defaults(to: 0)
            table.column("branch", .text)
            table.column("worktree", .text)
            table.column("session_id", .text)
            table.column("created_at", .double).notNull()
            table.column("updated_at", .double).notNull()
            table.column("finished_at", .double)
        }
        try db.create(index: "tasks_by_employee", on: "tasks", columns: ["employee_id", "finished_at"])
        try db.create(table: "task_edges") { table in
            table.column("goal_id", .text).notNull().references("goals", onDelete: .cascade)
            table.column("task_id", .text).notNull()
            table.column("after_task_id", .text).notNull()
            table.column("kind", .text).notNull()  // "depends" or "serial"
            table.primaryKey(["goal_id", "task_id", "after_task_id"])
        }
        try db.create(table: "sessions") { table in
            table.primaryKey("id", .text)
            table.column("goal_id", .text).notNull()
            table.column("task_id", .text).notNull()
            table.column("employee_id", .text)
            table.column("purpose", .text).notNull()  // work, review, qa, plan, meeting, canary
            table.column("cli_session_id", .text)
            table.column("pid", .integer)
            table.column("pgid", .integer)
            table.column("process_start", .double)
            table.column("state", .text).notNull()
            table.column("log_path", .text)
            table.column("started_at", .double).notNull()
            table.column("ended_at", .double)
        }
        try db.create(table: "events") { table in
            table.autoIncrementedPrimaryKey("seq")
            table.column("timestamp", .double).notNull()
            table.column("goal_id", .text)
            table.column("task_id", .text)
            table.column("session_id", .text)
            table.column("employee_id", .text)
            table.column("kind", .text).notNull()
            table.column("payload", .text).notNull().defaults(to: "{}")
        }
        try db.create(index: "events_by_employee", on: "events", columns: ["employee_id", "timestamp"])
        try db.create(index: "events_by_goal", on: "events", columns: ["goal_id", "seq"])
        // Events are append-only: the record of what happened is never rewritten.
        try db.execute(
            sql: """
                CREATE TRIGGER events_no_update BEFORE UPDATE ON events
                BEGIN SELECT RAISE(ABORT, 'events are append-only'); END;
                CREATE TRIGGER events_no_delete BEFORE DELETE ON events
                BEGIN SELECT RAISE(ABORT, 'events are append-only'); END;
                """)
        try db.create(table: "approvals") { table in
            table.primaryKey("id", .text)
            table.column("session_id", .text).notNull()
            table.column("goal_id", .text).notNull()
            table.column("task_id", .text).notNull()
            table.column("tool", .text).notNull()
            table.column("summary", .text).notNull()
            table.column("input_hash", .text).notNull()
            table.column("rule", .text)
            table.column("state", .text).notNull()  // pending, allowed, denied, expired
            table.column("note", .text)
            table.column("created_at", .double).notNull()
            table.column("answered_at", .double)
        }
        try db.create(table: "grants") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("kind", .text).notNull()  // single, persistent, network
            table.column("session_id", .text)
            table.column("employee_id", .text)
            table.column("tool", .text).notNull()
            table.column("match", .text).notNull()  // input hash (single) or normalised pattern (persistent)
            table.column("approval_id", .text)
            table.column("created_at", .double).notNull()
            table.column("expires_at", .double)
            table.column("used_at", .double)
            table.column("revoked_at", .double)
        }
        try db.create(table: "questions") { table in
            table.primaryKey("id", .text)
            table.column("session_id", .text).notNull()
            table.column("goal_id", .text).notNull()
            table.column("task_id", .text).notNull()
            table.column("question", .text).notNull()
            table.column("options_json", .text).notNull().defaults(to: "[]")
            table.column("recommended", .text)
            table.column("kind", .text)
            table.column("state", .text).notNull()  // pending, answered
            table.column("answer", .text)
            table.column("created_at", .double).notNull()
            table.column("answered_at", .double)
        }
        try db.create(table: "usage") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("timestamp", .double).notNull()
            table.column("goal_id", .text)
            table.column("session_id", .text)
            table.column("employee_id", .text)
            table.column("input_tokens", .integer).notNull().defaults(to: 0)
            table.column("output_tokens", .integer).notNull().defaults(to: 0)
            table.column("cache_write_tokens", .integer).notNull().defaults(to: 0)
            table.column("cache_read_tokens", .integer).notNull().defaults(to: 0)
            table.column("tool_calls", .integer).notNull().defaults(to: 0)
        }
        try db.create(index: "usage_by_goal", on: "usage", columns: ["goal_id", "timestamp"])
        try db.create(table: "settings") { table in
            table.primaryKey("key", .text)
            table.column("value", .text).notNull()
        }
    }
}

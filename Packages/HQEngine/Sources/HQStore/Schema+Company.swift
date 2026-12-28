import Foundation
import GRDB

/// The company's tables (M6), newest first.
extension Schema {
    /// v13 (M6, owner change 13): what the CEO decided. The database refuses a topic that is always the owner's, so no
    /// code path can record one, and nothing is done without its record.
    @Sendable static func v13(_ db: Database) throws {
        try db.create(table: "ceo_decisions") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("goal_id", .text)
            table.column("task_id", .text)
            table.column("topic", .text).notNull()
            table.column("question", .text).notNull()
            table.column("options_json", .text).notNull()
            table.column("choice", .text).notNull()
            table.column("why", .text).notNull()
            table.column("rule", .text).notNull()
            table.column("created_at", .double).notNull()
            table.column("started_at", .double)
            table.column("overturned_at", .double)
            table.column("asked_for_at", .double)
            table.column("undo_json", .text)
            table.column("affects_json", .text).notNull()
            table.check(
                sql: """
                    topic IN ('big-goal', 'web', 'permanent-staff', 'plan-scope', 'training-rules', 'unsure', 'plan',
                      'replan', 'question', 'meeting', 'model-size', 'temporary-staff', 'training-wording')
                    """)
        }
        // Training's changes: when they were judged, by whom, and why one still waits for the owner.
        try db.alter(table: "card_proposals") { table in
            table.add(column: "judged_at", .double)
            table.add(column: "by_ceo", .boolean).notNull().defaults(to: false)
            table.add(column: "owner_why", .text)
        }
        try db.create(index: "decisions_by_goal", on: "ceo_decisions", columns: ["goal_id", "created_at"])
    }

    /// v19 (owner change 23): the folders the owner granted, what a goal is for when HQ gave it itself, and the left-out
    /// files a held call names.
    @Sendable static func v19(_ db: Database) throws {
        try db.create(table: "project_folders") { table in
            table.primaryKey("project", .text)
            table.column("path", .text).notNull().unique()
            table.column("bookmark", .blob)
            table.column("kind", .text).notNull()
            table.column("access", .text).notNull()
            table.column("left_out", .integer).notNull().defaults(to: 0)
            table.column("added_at", .double).notNull()
            table.column("brief_json", .text)
            // The folder as it was at the last brief, and as it was last seen.
            table.column("briefed", .text)
            table.column("seen", .text)
            table.column("seen_at", .double)
            table.check(sql: "access IN ('read_only', 'work') AND kind IN ('git', 'folder')")
        }
        try db.alter(table: "goals") { $0.add(column: "purpose", .text) }
        try db.alter(table: "approvals") { $0.add(column: "files", .text) }
    }

    /// v18 (owner change 19): the brain a goal was given, a task works on and a run used.
    @Sendable static func v18(_ db: Database) throws {
        for name in ["goals", "tasks", "sessions"] {
            try db.alter(table: name) { $0.add(column: "brain", .text) }
        }
    }

    /// v17 (owner change 18): the office has no levels any more. Their progress and what was counted for them go; which
    /// goals were pruned stays.
    @Sendable static func v17(_ db: Database) throws {
        try Table("settings").filter(Column("key") == "office.level").deleteAll(db)
        try db.alter(table: "pruned_goals") { table in
            table.drop(column: "days")
            table.drop(column: "checks")
        }
    }

    /// v16 (M6, history kept for a set time): the goals whose history went to the Trash, with the days worked and the
    /// first tests that count for the office's levels. Events stay append-only for every other goal.
    @Sendable static func v16(_ db: Database) throws {
        try db.create(table: "pruned_goals") { table in
            table.primaryKey("goal_id", .text)
            table.column("pruned_at", .double).notNull()
            table.column("days", .text).notNull()
            table.column("checks", .text).notNull()
        }
        try db.execute(
            sql: """
                DROP TRIGGER events_no_delete;
                CREATE TRIGGER events_no_delete BEFORE DELETE ON events
                WHEN NOT EXISTS (SELECT 1 FROM pruned_goals WHERE goal_id = OLD.goal_id)
                BEGIN SELECT RAISE(ABORT, 'events are append-only'); END;
                """)
    }

    /// v15 (M6): an employee's History reads their runs, newest first.
    @Sendable static func v15(_ db: Database) throws {
        try db.create(index: "sessions_by_employee", on: "sessions", columns: ["employee_id", "started_at"])
    }

    /// v14 (trial finding 28): the goal this one builds on, and the closed goal it is a restart of.
    @Sendable static func v14(_ db: Database) throws {
        try db.alter(table: "goals") { table in
            table.add(column: "after_goal_id", .text)
            table.add(column: "restart_of", .text)
        }
    }

    /// v12 (M6, training): sessions, drill scores, proposed changes, what each night managed, and who goes first because
    /// their tools changed.
    @Sendable static func v12(_ db: Database) throws {
        try db.create(table: "training_sessions") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("employee_id", .text).notNull()
            table.column("role", .text).notNull()
            table.column("night", .integer).notNull()
            table.column("state", .text).notNull()
            table.column("started_at", .double).notNull()
            table.column("finished_at", .double)
            table.column("learned_json", .text).notNull()
            table.column("notes_before_json", .text)
            table.column("notes_after_json", .text)
            table.column("notes_reverted", .boolean).notNull()
        }
        try db.create(index: "training_by_employee", on: "training_sessions", columns: ["employee_id", "night"])
        try db.create(table: "drill_scores") { table in
            table.column("session_id", .integer).notNull().references("training_sessions", onDelete: .cascade)
            table.column("employee_id", .text).notNull()
            table.column("drill", .text).notNull()
            table.column("title", .text).notNull()
            table.column("score", .double).notNull()
            table.column("why", .text).notNull()
            table.column("created_at", .double).notNull()
        }
        try db.create(index: "scores_by_employee", on: "drill_scores", columns: ["employee_id", "created_at"])
        try db.create(table: "card_proposals") { table in
            table.autoIncrementedPrimaryKey("id")
            table.column("session_id", .integer).notNull().references("training_sessions", onDelete: .cascade)
            table.column("role", .text).notNull()
            table.column("target", .text).notNull()
            table.column("before", .text).notNull()
            table.column("after", .text).notNull()
            table.column("why", .text).notNull()
            table.column("state", .text).notNull()
            table.column("created_at", .double).notNull()
            table.column("answered_at", .double)
            table.column("drill", .text)
        }
        try db.create(table: "training_nights") { table in
            table.primaryKey("night", .integer)
            table.column("planned", .integer).notNull()
            table.column("short", .text)
        }
        try db.create(table: "training_hurry") { table in
            table.primaryKey("employee_id", .text)
            table.column("created_at", .double).notNull()
        }
    }

    /// v11 (M6, the Staff window's chart): how many tasks of each role worked and waited, whenever any did.
    @Sendable static func v11(_ db: Database) throws {
        try db.create(table: "workload") { table in
            table.column("timestamp", .double).notNull()
            table.column("role", .text).notNull()
            table.column("ready", .integer).notNull()
            table.column("working", .integer).notNull()
            table.primaryKey(["timestamp", "role"])
        }
    }

    /// v10 (M6, hiring by workload): each project's priority. Projects are named on goals; one without a row here is
    /// Normal.
    @Sendable static func v10(_ db: Database) throws {
        try db.create(table: "projects") { table in
            table.primaryKey("name", .text)
            table.column("priority", .text).notNull()
            table.column("created_at", .double).notNull()
        }
    }

    /// v9 (M6, the company): everyone who works here now; who came and went is in `events`. The database itself keeps
    /// at least one permanent employee per role, so no code path can go below it. Older tasks get the employee their
    /// role stands for, and the two roles that were renamed get their new names.
    @Sendable static func v9(_ db: Database) throws {
        try db.create(table: "employees") { table in
            table.primaryKey("id", .text)
            table.column("role", .text).notNull()
            table.column("name", .text).notNull()
            table.column("permanent", .boolean).notNull()
            table.column("hired_at", .double).notNull()
        }
        try db.create(index: "employees_by_role", on: "employees", columns: ["role"])
        let last = "OLD.permanent AND (SELECT count(*) FROM employees WHERE role = OLD.role AND permanent) <= 1"
        let refuse = "BEGIN SELECT RAISE(ABORT, 'every role keeps at least one permanent employee'); END"
        try db.execute(
            sql: """
                CREATE TRIGGER employees_minimum_delete BEFORE DELETE ON employees WHEN \(last) \(refuse);
                CREATE TRIGGER employees_minimum_update BEFORE UPDATE OF role, permanent ON employees
                WHEN (NEW.role IS NOT OLD.role OR NOT NEW.permanent) AND \(last) \(refuse);
                """)
        for (old, new) in [("product-lead", "product-manager"), ("designer", "ui-ux-designer")] {
            try db.execute(sql: "UPDATE tasks SET role = ? WHERE role = ?", arguments: [new, old])
            try db.execute(sql: "UPDATE grants SET employee_id = ? WHERE employee_id = ?", arguments: [new, old])
        }
        try db.execute(sql: "UPDATE tasks SET employee_id = role WHERE employee_id IS NULL")
    }
}

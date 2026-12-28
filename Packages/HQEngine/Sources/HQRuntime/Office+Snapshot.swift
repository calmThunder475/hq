import Foundation
import GRDB
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// One held call, as the Inbox, the menu bar and a notification show it.
public struct PendingApproval: Sendable, Equatable, Identifiable {
    public var id: String
    public var goal: String
    public var task: String
    /// The asking employee's role slug (`backend-developer`).
    public var role: String
    public var tool: String
    /// The exact command or path, redacted.
    public var summary: String
    /// Present when "Always for this employee" may be offered.
    public var pattern: String?
    /// The domains a network answer may name; empty when the call needs none.
    public var domains: [String]
    public var createdAt: Date
    /// The first lines a held file change would write, redacted.
    public var preview: String?
    /// Who asks, by name; without one the role is said instead.
    public var name: String?
    /// For a file HQ left out of its copy of a project: which one and why.
    public var leftOut: String?

    public init(
        id: String, goal: String, task: String, role: String, tool: String, summary: String, pattern: String?,
        domains: [String], createdAt: Date, preview: String? = nil
    ) {
        self.id = id
        self.goal = goal
        self.task = task
        self.role = role
        self.tool = tool
        self.summary = summary
        self.pattern = pattern
        self.domains = domains
        self.createdAt = createdAt
        self.preview = preview
    }

    /// "Backend developer 2": their name, or the role in sentence case.
    public var requester: String {
        if let name { return name }
        let words = role.split(separator: "-").map(String.init)
        guard let first = words.first else { return "An employee" }
        let acronyms: Set = ["ceo", "ui", "ux", "qa"]
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst())
            .map { acronyms.contains($0.lowercased()) ? $0.uppercased() : $0 }.joined(separator: " ")
    }

    /// DESIGN.md's notification title: "Backend developer wants to run a command".
    public var headline: String {
        switch tool {
        case _ where leftOut != nil: "\(requester) asks for a private file"
        case "Bash": "\(requester) wants to run a command"
        case "Edit", "Write", "MultiEdit", "NotebookEdit": "\(requester) wants to change a file"
        case "WebFetch", "WebSearch": "\(requester) wants to use the web"
        default: "\(requester) wants to use \(tool)"
        }
    }
}

/// What the menu bar and the window header show.
public struct OfficeSnapshot: Sendable, Equatable {
    public var working = 0
    public var approvals: [PendingApproval] = []
    /// Goals being planned or worked on (trial-run finding 7: never "quiet" while one is under way).
    public var goals = 0
    /// Everything waiting for the owner, held calls included: the menu bar, the Inbox's count and the office's parcels
    /// all come from this one list (R1).
    public var items: [OwnerItem] = []
    /// Pause everyone or Emergency stop is still in force.
    public var isPaused = false

    public init(working: Int = 0, approvals: [PendingApproval] = [], goals: Int = 0, items: [OwnerItem] = []) {
        self.working = working
        self.approvals = approvals
        self.goals = goals
        self.items = items
    }

    /// The menu bar line. While work is paused it says that, whatever the tasks' states say (trial finding 22), and
    /// still how many things wait for the owner.
    public func statusLine(paused: String?) -> String {
        guard let paused else { return statusLine }
        return "Work is paused: \(paused)" + (items.isEmpty ? "" : ", \(items.count) waiting")
    }

    /// The empty Inbox. "Your team is working" only when somebody is.
    public func emptyInbox(paused: String?) -> String {
        if let paused { return "No approvals waiting. Work is paused: \(paused)." }
        if working > 0 { return "No approvals waiting. Your team is working." }
        return "No approvals waiting. \(statusLine)."
    }

    /// DESIGN.md's menu bar line: "Office is quiet", "3 working, 1 waiting", or "1 goal under way".
    public var statusLine: String {
        if isPaused, working == 0 {
            return items.isEmpty ? "Everyone is paused" : "Everyone is paused, \(items.count) waiting"
        }
        var parts: [String] = []
        if working > 0 { parts.append("\(working) working") }
        if !items.isEmpty { parts.append("\(items.count) waiting") }
        if parts.isEmpty, goals > 0 { parts.append("\(goals) \(goals == 1 ? "goal" : "goals") under way") }
        return parts.isEmpty ? "Office is quiet" : parts.joined(separator: ", ")
    }
}

/// What one brain did for a goal.
public struct BrainUsage: Sendable, Equatable {
    public let brain: Brain
    public let runs: Int
    public let tokens: Int

    /// "Codex 2 runs, 30,100 tokens".
    public var line: String {
        "\(brain.title) \(runs) \(runs == 1 ? "run" : "runs"), \(tokens.formatted()) tokens"
    }
}

/// Tokens and tool calls for one goal, as the Usage page shows them.
public struct GoalUsage: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var runs: Int
    public var toolCalls: Int
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheReadTokens: Int
    public var cacheWriteTokens: Int
    /// By model size, with the estimated saving, once the router picked a model.
    public var split: UsageSplit?
    /// By brain, once a goal ran on more than Claude Code.
    public var brains: [BrainUsage] = []

    public init(
        id: String, title: String, runs: Int, toolCalls: Int, inputTokens: Int, outputTokens: Int,
        cacheReadTokens: Int, cacheWriteTokens: Int
    ) {
        self.id = id
        self.title = title
        self.runs = runs
        self.toolCalls = toolCalls
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
    }

    public var totalTokens: Int { inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens }
}

extension Office {
    public func snapshot() throws -> OfficeSnapshot {
        try store.read { db in
            let working = try TaskRecord.filter(Column("state") == "working").fetchCount(db)
            let pending = try ApprovalRecord.filter(Column("state") == ApprovalRecord.State.pending.rawValue)
                .order(Column("created_at")).fetchAll(db)
            var tasks: [String: TaskRecord] = [:]
            for task in try TaskRecord.fetchAll(db) { tasks["\(task.goalId)/\(task.id)"] = task }
            let names = try EmployeeRecord.fetchAll(db).reduce(into: [:]) { $0[$1.id] = $1.name }
            let active = try GoalRecord.filter(
                [GoalState.planning.rawValue, GoalState.running.rawValue].contains(Column("state"))
                    && Column("id") != DemoGoal.id
            ).fetchCount(db)
            var snapshot = OfficeSnapshot(
                working: working,
                approvals: pending.map { record in
                    let task = tasks["\(record.goalId)/\(record.taskId)"]
                    var approval = PendingApproval(
                        id: record.id, goal: record.goalId, task: record.taskId,
                        role: task?.role ?? "", tool: record.tool,
                        summary: record.summary, pattern: record.pattern,
                        domains: Orchestrator.offeredDomains(record), createdAt: record.createdAt,
                        preview: record.preview)
                    approval.leftOut = record.files == nil ? nil : record.rule
                    approval.name = task.flatMap { names[$0.who] }
                    return approval
                }, goals: active, items: try OwnerItem.all(db))
            snapshot.isPaused = try !Self.pausedTogether(db).isEmpty
            return snapshot
        }
    }

    /// Usage per goal, newest goal first; the demo is left out.
    public func usage() throws -> [GoalUsage] {
        var usage = try store.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: """
                    SELECT g.id, g.title, COUNT(u.id) AS runs, COALESCE(SUM(u.tool_calls), 0) AS tools,
                      COALESCE(SUM(u.input_tokens), 0) AS input, COALESCE(SUM(u.output_tokens), 0) AS output,
                      COALESCE(SUM(u.cache_read_tokens), 0) AS reads, COALESCE(SUM(u.cache_write_tokens), 0) AS writes
                    FROM goals g LEFT JOIN usage u ON u.goal_id = g.id
                    WHERE g.id != ? GROUP BY g.id ORDER BY g.created_at DESC
                    """, arguments: [DemoGoal.id])
            return rows.map { row in
                GoalUsage(
                    id: row["id"], title: row["title"], runs: row["runs"], toolCalls: row["tools"],
                    inputTokens: row["input"], outputTokens: row["output"], cacheReadTokens: row["reads"],
                    cacheWriteTokens: row["writes"])
            }
        }
        if let training = try store.read({ db in
            try Row.fetchOne(
                db,
                sql: """
                    SELECT COUNT(*) AS runs, SUM(tool_calls) AS tools, SUM(input_tokens) AS input,
                      SUM(output_tokens) AS output, SUM(cache_read_tokens) AS reads, SUM(cache_write_tokens) AS writes
                    FROM usage WHERE goal_id = ? HAVING COUNT(*) > 0
                    """, arguments: [TrainingBook.goal]
            ).map { row in
                GoalUsage(
                    id: TrainingBook.goal, title: "Training", runs: row["runs"], toolCalls: row["tools"],
                    inputTokens: row["input"], outputTokens: row["output"], cacheReadTokens: row["reads"],
                    cacheWriteTokens: row["writes"])
            }
        }) {
            usage.append(training)
        }
        let brains = try brainUsage()
        for index in usage.indices {
            usage[index].split = try store.usageSplit(goal: usage[index].id)
            usage[index].brains = brains[usage[index].id] ?? []
        }
        return usage
    }

    private func brainUsage() throws -> [String: [BrainUsage]] {
        let rows = try store.read { db in
            try Row.fetchAll(
                db,
                sql: """
                    SELECT u.goal_id AS goal, COALESCE(s.brain, 'claude-code') AS brain, COUNT(*) AS runs,
                      SUM(u.input_tokens + u.output_tokens + u.cache_write_tokens + u.cache_read_tokens) AS tokens
                    FROM usage u JOIN sessions s ON s.id = u.session_id GROUP BY 1, 2 ORDER BY 1, 2
                    """
            ).compactMap { row in
                Brain(rawValue: row["brain"]).map {
                    (
                        goal: row["goal"] as String? ?? "",
                        use: BrainUsage(brain: $0, runs: row["runs"], tokens: row["tokens"])
                    )
                }
            }
        }
        return Dictionary(grouping: rows, by: \.goal).mapValues { $0.map(\.use) }
            .filter { $0.value.contains { $0.brain != .claudeCode } }
    }

    func owner(of goal: String) -> Orchestrator { goal == DemoGoal.id ? demo : orchestrator }

    /// Moves a goal as far as it goes. A kick while the goal is already moving asks for one more pass when that
    /// one ends, so an answer given mid-pass is never left waiting.
    @discardableResult
    public func kick(_ goal: String) async -> GoalProgress? {
        if driving.contains(goal) {
            again.insert(goal)
            return nil
        }
        driving.insert(goal)
        defer { driving.remove(goal) }
        var progress: GoalProgress?
        repeat {
            again.remove(goal)
            do {
                progress = try await owner(of: goal).advance(goal)
                lastError[goal] = nil
            } catch {
                progress = nil
                lastError[goal] = String(describing: error)
            }
        } while again.contains(goal)
        lastProgress[goal] = progress
        for waiter in waiters.removeValue(forKey: goal) ?? [] { waiter.resume() }
        return progress
    }

    /// While nobody works and no goal moves: a number that stays the same until something is written. Nil otherwise.
    public var stillness: Int? {
        let isMoving =
            !driving.isEmpty || canaryRunning || !brainWork.isEmpty || !orchestrator.pulses.isEmpty
            || !demo.pulses.isEmpty
        return isMoving ? nil : store.writes
    }

    /// The Mac slept: the tools are looked at again, and every unfinished goal gets a push. A run that broke meanwhile
    /// follows the recovery rules, as after a relaunch.
    public func macWoke() async {
        await refresh()
        for goal in (try? unfinishedGoals()) ?? [] { Task { await self.kick(goal) } }
    }

    /// Waits until a goal is no longer moving (an answer's own `kick` included) and returns where it stopped.
    public func settle(_ goal: String) async -> GoalProgress? {
        if driving.contains(goal) {
            await withCheckedContinuation { waiters[goal, default: []].append($0) }
        }
        return lastProgress[goal]
    }

    /// Starts (or continues) the demo goal.
    @discardableResult
    public func runDemo() async throws -> GoalProgress? {
        if try store.goal(DemoGoal.id) == nil { return try await demo.startDemo() }
        return await kick(DemoGoal.id)
    }
}

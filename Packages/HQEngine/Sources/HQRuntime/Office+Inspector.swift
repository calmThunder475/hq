import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator
import HQStore

/// One line of a run's live log, in plain words.
public struct LogLine: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable { case said, did, trouble, ended }
    public var id: Int
    public var time: Date
    public var kind: Kind
    public var text: String
    /// The tool that was used, and on what.
    public var tool: String?
    public var detail: String?
}

/// What an employee is on now, or was on last: the inspector's Now tab.
public struct EmployeeNow: Sendable, Equatable {
    public var goal: String
    public var goalTitle: String
    public var task: TaskSummary
    /// "Reviewing", "Testing", "Planning": what their run is for.
    public var purpose: String
    /// A run is live.
    public var isRunning: Bool
    public var started: Date?
    public var log: [LogLine]
    var logPath: String?
    /// Everything they changed so far; empty for work that changes no files.
    public var files: [FileStat] = []
    /// Their last run ended badly.
    public var crash: CrashDetails?

    /// The goal is merged, discarded or failed.
    public var isOver = false

    /// Pause, Stop and a message make sense for a task under way, never for the CEO's planning.
    public var isTheirs: Bool { task.id != "plan" && !isOver }
    public var canWrite: Bool { canResume || (isRunning && canPause) }
    public var canPause: Bool { isTheirs && [.working, .inReview, .planned].contains(task.state) }
    public var canResume: Bool { isTheirs && task.state == .paused }
    public var canStop: Bool { canPause || canResume }
}

extension Office {
    public static let logLineCount = 60

    private struct Found { var goal, task: String, session: SessionRecord? }

    /// What `employee` (their staff id) does now: a live run first, then an open task, then the last one they had.
    public func now(of employee: String, lines: Int = logLineCount) throws -> EmployeeNow? {
        let pulses = orchestrator.pulses + demo.pulses
        let pulse = pulses.first { $0.employee == employee && $0.purpose != .training }
        let found = try store.read { db -> Found? in
            let mine = SessionRecord.filter(Column("employee_id") == employee && Column("purpose") != "training")
                .order(Column("rowid").desc)
            if let pulse {
                return Found(
                    goal: pulse.goal, task: pulse.task, session: try SessionRecord.fetchOne(db, key: pulse.session))
            }
            let tasks = try TaskRecord.filter(
                Column("employee_id") == employee || (Column("employee_id") == nil && Column("role") == employee)
            ).fetchAll(db)
            let live = Set(try GoalRecord.fetchAll(db).filter { !$0.state.isOver }.map(\.id))
            let open = tasks.filter { live.contains($0.goalId) && !($0.taskState?.isFinished ?? true) }
                .max { ($0.isUnderWay ? 1 : 0, $0.updatedAt) < ($1.isUnderWay ? 1 : 0, $1.updatedAt) }
            if let open {
                let last = try mine.filter(Column("goal_id") == open.goalId && Column("task_id") == open.id)
                    .fetchOne(db)
                return Found(goal: open.goalId, task: open.id, session: last)
            }
            return try mine.fetchOne(db).map { Found(goal: $0.goalId, task: $0.taskId, session: $0) }
        }
        guard let found, let goal = try store.goal(found.goal) else { return nil }
        let session = found.session
        var now = EmployeeNow(
            goal: goal.id, goalTitle: goal.title, task: try summary(of: found.task, in: goal, session: session),
            purpose: Self.purpose(session?.purpose), isRunning: pulse != nil, started: session?.startedAt,
            log: [])
        now.logPath = session?.logPath
        if lines > 0, let path = session?.logPath {
            let worktree = try store.tasks(goal: goal.id).first { $0.id == found.task }?.worktree
            now.log = Self.log(
                at: URL(filePath: path), redactor: store.redactor, within: worktree.map { URL(filePath: $0) },
                count: lines)
        }
        now.isOver = goal.state.isOver
        if pulse == nil, session?.state == "crashed" || now.task.state == .failed {
            now.crash = try crashDetails(goal: goal.id, task: found.task)
        }
        return now
    }

    private func summary(of task: String, in goal: GoalRecord, session: SessionRecord?) throws -> TaskSummary {
        guard let record = try store.tasks(goal: goal.id).first(where: { $0.id == task }) else {
            return TaskSummary(
                id: task, title: task == "plan" ? "Plan the goal" : task, role: "ceo",
                state: session?.state == "running" ? .working : .done)
        }
        var summary = TaskSummary(
            id: record.id, title: record.title, role: record.role, state: record.taskState ?? .planned,
            detail: record.detail)
        if let route = session?.route {
            summary.route = route
            summary.modelName = router.catalog.name(route.model)
        }
        return summary
    }

    /// The files a task has changed. Runs git, so it stays off the office's own queue.
    nonisolated public func changes(goal: String, task: String) async -> [FileStat] {
        guard let record = try? store.goal(goal), let json = record.repoJson,
            let repo = try? JSONDecoder().decode(GoalRepo.self, from: Data(json.utf8)),
            let path = try? store.tasks(goal: goal).first(where: { $0.id == task })?.worktree,
            FileManager.default.fileExists(atPath: path)
        else { return [] }
        return (try? git.liveChanges(repo, worktree: URL(filePath: path))) ?? []
    }

    static func purpose(_ purpose: String?) -> String {
        switch purpose.flatMap(RunPurpose.init(rawValue:)) {
        case .plan: "Planning"
        case .review: "Reviewing"
        case .qa: "Testing"
        case .meeting: "In a meeting"
        case .training: "Training"
        default: "Working"
        }
    }

    // MARK: What the owner does

    public func send(_ text: String, goal: String, task: String) async throws {
        try await owner(of: goal).send(text, goal: goal, task: task)
    }

    public func pause(goal: String, task: String) async throws {
        try await owner(of: goal).pause(goal: goal, task: task)
    }

    public func resume(goal: String, task: String) async throws {
        try await owner(of: goal).unpause(goal: goal, task: task)
        Task { await self.kick(goal) }
    }

    public func stop(goal: String, task: String) async throws {
        try await owner(of: goal).stop(goal: goal, task: task)
    }

    // MARK: The log

    /// The end of a run's log. Every line was redacted when it was written, and is again here.
    /// Paths in the employee's own folder are written without it.
    static func log(at url: URL, redactor: Redactor, within folder: URL? = nil, count: Int = logLineCount) -> [LogLine]
    {
        let decoder = JSONDecoder()
        let raw = tail(of: url, count: count * 3)
        let lines = raw.enumerated().compactMap { index, line -> LogLine? in
            guard let entry = try? decoder.decode(RunLogEntry.self, from: Data(line.utf8)), entry.kind == "agent.event",
                let event = try? decoder.decode(AgentEvent.self, from: Data(entry.payload.utf8)),
                let (kind, text) = words(for: event)
            else { return nil }
            func plain(_ text: String) -> String {
                redactor.redact(folder.map { text.replacingOccurrences(of: $0.path + "/", with: "") } ?? text)
            }
            var line = LogLine(
                id: index, time: Date(timeIntervalSince1970: entry.time), kind: kind, text: plain(text))
            if case .toolStart(_, let name, let summary) = event { (line.tool, line.detail) = (name, plain(summary)) }
            return line
        }
        return Array(lines.suffix(count))
    }

    private struct RunLogEntry: Decodable {
        var time: Double
        var kind: String
        var payload: String
    }

    /// An event as the owner reads it; nil for the CLI's own housekeeping.
    static func words(for event: AgentEvent) -> (LogLine.Kind, String)? {
        switch event {
        case .text(let text):
            let plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return plain.isEmpty ? nil : (.said, plain)
        case .toolStart(_, let name, let summary): return (.did, "\(verb(name)) \(summary)")
        case .toolResult(_, true, let summary): return (.trouble, summary.isEmpty ? "That didn't work." : summary)
        case .permissionDenied(let tool, let reason):
            return (.trouble, "HQ said no to \(tool)\(reason.isEmpty ? "" : ": \(reason)")")
        case .rateLimit(let limit) where limit.isLimited: return (.trouble, "Your usage limit is reached.")
        case .result(let result): return (.ended, result.isError ? "The run ended with an error." : "Finished.")
        case .exited(let status) where status != 0: return (.ended, "The run stopped (\(status)).")
        default: return nil
        }
    }

    private static func verb(_ tool: String) -> String {
        switch tool {
        case "Bash": "Ran"
        case "Read", "NotebookRead": "Read"
        case "Edit", "MultiEdit", "NotebookEdit": "Changed"
        case "Write": "Wrote"
        case "Grep", "Glob", "LS": "Looked for"
        case "WebSearch": "Searched the web for"
        case "WebFetch": "Opened"
        case "Skill": "Used the skill"
        default: "Used \(tool):"
        }
    }
}

extension TaskRecord {
    fileprivate var isUnderWay: Bool { taskState != .planned }
}

extension GoalState {
    /// Nothing more happens to it.
    var isOver: Bool { [.merged, .discarded, .failed].contains(self) }
}

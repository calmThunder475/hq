import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// A goal exported for replay (CEO E1), from the store's coarse events and each run's session log: the
/// FakeAdapter timeline per run (`adapter_events`) and the owner's
/// decisions with their sequence points (`owner_decisions`). `task_states` is what a replay must reproduce.
public struct GoalReplay: Sendable, Equatable, Codable {
    public static let currentFormat = "hq-goal-replay/1"

    public struct Goal: Sendable, Equatable, Codable {
        public var id: String
        public var title: String
        public var prompt: String
        public var budgetToolCalls: Int?

        enum CodingKeys: String, CodingKey {
            case id, title, prompt
            case budgetToolCalls = "budget_tool_calls"
        }
    }

    public var format: String
    public var goal: Goal
    public var adapterEvents: Scenario
    public var ownerDecisions: [OwnerDecision]
    /// How many times the goal advanced; replay advances it as often.
    public var advances: Int
    /// Each task's state sequence, `blocked(reason)` for blocked states.
    public var taskStates: [String: [String]]

    enum CodingKeys: String, CodingKey {
        case format, goal, advances
        case adapterEvents = "adapter_events"
        case ownerDecisions = "owner_decisions"
        case taskStates = "task_states"
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> GoalReplay {
        try JSONDecoder().decode(GoalReplay.self, from: data)
    }
}

/// Exports a goal from the store as a `GoalReplay`. Every text field goes through the `Redactor`, absolute
/// worktree paths become `{{cwd}}` and the home folder becomes `~`, so an export never carries a key, the
/// owner's user name or their folder layout.
public struct ScenarioExporter: Sendable {
    let store: HQStore
    let redactor: Redactor
    let home: String

    public init(
        store: HQStore, redactor: Redactor = Redactor(),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.store = store
        self.redactor = redactor
        self.home = home.standardizedFileURL.path
    }

    public func export(goal id: String) throws -> GoalReplay {
        guard let goal = try store.goal(id) else { throw OrchestratorError.unknownGoal(id) }
        let (sessions, events) = try store.read { db in
            (
                try SessionRecord.filter(Column("goal_id") == id).order(sql: "rowid").fetchAll(db),
                try EventRecord.filter(Column("goal_id") == id).order(Column("seq")).fetchAll(db)
            )
        }
        var runs: [Scenario.Script] = []
        var shapes: [String: Int] = [:]
        for session in sessions {
            guard let purpose = RunPurpose(rawValue: session.purpose) else { continue }
            let shape = "\(session.purpose)/\(session.taskId)/\(session.attempt)/\(session.resumed)"
            shapes[shape, default: 0] += 1
            let mine = try Self.logEvents(session)
            runs.append(
                Scenario.Script(
                    match: Scenario.Match(
                        purpose: purpose, task: session.taskId, attempt: session.attempt, resume: session.resumed,
                        occurrence: shapes[shape]),
                    steps: steps(mine, startedAt: session.startedAt)))
        }
        var advances = 0
        var decisions: [OwnerDecision] = []
        var states: [String: [String]] = [:]
        for event in events {
            switch event.kind {
            case OwnerDecision.advancedKind: advances += 1
            case OwnerDecision.kind:
                guard var decision = try? JSONDecoder().decode(OwnerDecision.self, from: Data(event.payload.utf8))
                else { continue }
                decision.seq = advances
                decision.text = decision.text.map(clean)
                decisions.append(decision)
            case Self.stateKind:
                if let task = event.taskId, let state = Self.state(event.payload) {
                    states[task, default: []].append(state)
                }
            default: continue
            }
        }
        return GoalReplay(
            format: GoalReplay.currentFormat,
            goal: .init(
                id: goal.id, title: clean(goal.title), prompt: clean(goal.prompt), budgetToolCalls: goal.budgetToolCalls
            ),
            adapterEvents: Scenario(
                name: "replay-\(goal.id)", summary: "Exported from goal \(goal.id).", derivedFrom: [], runs: runs),
            ownerDecisions: decisions, advances: advances, taskStates: states)
    }

    static let stateKind = "task.state"

    /// A run's session log as engine events, for `map`.
    static func logEvents(_ session: SessionRecord) throws -> [EventRecord] {
        guard let path = session.logPath else { return [] }
        return try SessionLog.read(URL(filePath: path)).map { line in
            EventRecord(
                timestamp: Date(timeIntervalSince1970: line.time), kind: line.kind, payload: line.payload,
                goalId: session.goalId, taskId: session.taskId, sessionId: session.id)
        }
    }

    /// Each task's state sequence as stored (for a replayed goal, to compare with its export).
    public static func taskStates(goal: String, store: HQStore) throws -> [String: [String]] {
        let events = try store.read { db in
            try EventRecord.filter(Column("goal_id") == goal && Column("kind") == stateKind).order(Column("seq"))
                .fetchAll(db)
        }
        return events.reduce(into: [:]) { states, event in
            if let task = event.taskId, let state = state(event.payload) { states[task, default: []].append(state) }
        }
    }

    static func state(_ payload: String) -> String? {
        guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: Data(payload.utf8)),
            let state = object["state"]?.stringValue
        else { return nil }
        return object["reason"]?.stringValue.map { "\(state)(\($0))" } ?? state
    }

    // MARK: Steps

    /// One run's steps. A gate question is recorded as the adapter asks, which can be just before the
    /// executor records the tool call itself: it is placed right after that call.
    func steps(_ events: [EventRecord], startedAt: Date) -> [Scenario.Step] {
        var steps: [Scenario.Step] = []
        var pendingDecides: [Scenario.Step] = []
        var lastMs = 0
        for event in events {
            lastMs = max(lastMs, Int((event.timestamp.timeIntervalSince(startedAt) * 1000).rounded()))
            for var step in Self.map(event) {
                step.atMs = lastMs
                step = scrub(step)
                if let decide = step.decide {
                    let asked = steps.lastIndex { Self.toolName($0) == decide.tool }
                    let answered = steps.contains { $0.decide?.tool == decide.tool }
                    if asked == nil || answered { pendingDecides.append(step) } else { steps.append(step) }
                } else {
                    steps.append(step)
                    if let tool = Self.toolName(step),
                        let index = pendingDecides.firstIndex(where: { $0.decide?.tool == tool })
                    {
                        var decide = pendingDecides.remove(at: index)
                        decide.atMs = step.atMs  // times never go backwards
                        steps.append(decide)
                    }
                }
            }
        }
        // An exit always ends the run, after any decide that never found its call.
        let exit = steps.firstIndex { $0.exit != nil } ?? steps.endIndex
        let endMs = exit > 0 ? steps[exit - 1].atMs : 0
        steps.insert(
            contentsOf: pendingDecides.map { Scenario.Step(atMs: max($0.atMs, endMs), decide: $0.decide) }, at: exit)
        return steps
    }

    static func toolName(_ step: Scenario.Step) -> String? {
        guard case .object(let object)? = step.event,
            let block = object["message"]?.objectValue?["content"]?.arrayValue?.first?.objectValue,
            block["type"]?.stringValue == "tool_use"
        else { return nil }
        return block["name"]?.stringValue
    }

    static let writeTools: Set<String> = ["Write", "Edit", "MultiEdit", "NotebookEdit"]

    /// One stored engine event as FakeAdapter steps (at 0 ms; the caller times them). Stream events keep their
    /// type, task, tool name and redacted summary; a file write also writes a placeholder file, and a
    /// `git commit` commits. Events that aren't from a run (states, owner decisions) give no steps.
    public static func map(_ engineEvent: EventRecord) -> [Scenario.Step] {
        func step(
            event: JSONValue? = nil, decide: Scenario.Decide? = nil, write: Scenario.Write? = nil,
            commit: String? = nil, exit: Int32? = nil
        ) -> Scenario.Step {
            Scenario.Step(atMs: 0, event: event, decide: decide, write: write, commit: commit, exit: exit)
        }
        switch engineEvent.kind {
        case OwnerGate.askedKind:
            guard
                case .object(let object)? = try? JSONDecoder().decode(
                    JSONValue.self, from: Data(engineEvent.payload.utf8)),
                let tool = object["tool"]?.stringValue
            else { return [] }
            return [step(decide: Scenario.Decide(tool: tool, input: object["input"] ?? .object([:])))]
        case RunExecutor.agentEventKind:
            guard let event = try? JSONDecoder().decode(AgentEvent.self, from: Data(engineEvent.payload.utf8)) else {
                return [step(event: AgentEvent.unknown("?").streamJSON())]
            }
            switch event {
            case .exited(let status): return [step(exit: status)]
            case .toolStart(_, let name, let summary) where writeTools.contains(name):
                guard let path = relativePath(summary, engineEvent) else { return [step(event: event.streamJSON())] }
                return [
                    step(event: event.streamJSON()),
                    step(write: Scenario.Write(path: path, text: "replayed by {{task}}: \(path)\n")),
                ]
            case .toolStart(_, "Bash", let summary) where summary.contains("git commit"):
                return [step(event: event.streamJSON()), step(commit: "{{task}}: replayed")]
            default: return [step(event: event.streamJSON())]
            }
        default: return []
        }
    }

    /// The written file's path inside the task's worktree, or nil when it is outside it.
    static func relativePath(_ path: String, _ event: EventRecord) -> String? {
        guard let goal = event.goalId, let task = event.taskId else { return nil }
        for marker in ["/worktrees/\(goal)/\(task)/", "{{cwd}}/"] {
            if let range = path.range(of: marker) {
                let relative = String(path[range.upperBound...])
                return relative.isEmpty || relative.split(separator: "/").contains("..") ? nil : relative
            }
        }
        return path.hasPrefix("/") || path.hasPrefix("~") ? nil : path
    }

    // MARK: Cleaning

    func scrub(_ step: Scenario.Step) -> Scenario.Step {
        var step = step
        step.event = step.event.map(scrub)
        if var decide = step.decide {
            decide.input = scrub(decide.input)
            step.decide = decide
        }
        return step
    }

    func scrub(_ value: JSONValue) -> JSONValue {
        switch value {
        case .string(let text): .string(clean(text))
        case .array(let items): .array(items.map(scrub))
        case .object(let fields): .object(fields.mapValues(scrub))
        default: value
        }
    }

    static let worktreePattern = #"/[^\s"'`]*/worktrees/[^/\s"'`]+/[^/\s"'`]+"#

    /// Redacted, with worktree paths as `{{cwd}}` and the home folder as `~`.
    func clean(_ text: String) -> String {
        var text = redactor.redact(text).replacingOccurrences(
            of: Self.worktreePattern, with: "{{cwd}}", options: .regularExpression)
        if !home.isEmpty, home != "/" { text = text.replacingOccurrences(of: home, with: "~") }
        return text
    }
}

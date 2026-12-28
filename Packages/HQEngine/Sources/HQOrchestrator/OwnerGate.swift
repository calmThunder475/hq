import CryptoKit
import Foundation
import GRDB
import HQAdapters
import HQApprovals
import HQModel
import HQStore
import Synchronization

extension JSONValue {
    subscript(key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }

    /// SHA-256 of the input's canonical JSON: what a single-use grant matches.
    var canonicalHash: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(self)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// HQ's answer to `/decide`: the run's scope, state and grants go to the `DecisionEngine`, and an `ask` becomes a
/// pending approval that ends the run (spike run 6). The executor registers each run's scope before it starts;
/// a call from a run that isn't registered, or whose SessionStart handshake hasn't arrived, is denied.
public final class OwnerGate: ApprovalGate {
    let store: HQStore
    let engine: DecisionEngine
    let redactor: Redactor
    /// Approvals created during a run, by session, so the runner can block the task when it ends.
    private let holds = Mutex<[String: String]>([:])
    /// The scope of each run in flight, by goal and task, and whether its handshake arrived.
    private let runs = Mutex<[String: (scope: RunScope, handshake: Bool)]>([:])

    /// What each goal that is being worked on uses, against its budget.
    private let meters = Mutex<[String: BudgetMeter]>([:])

    public init(store: HQStore, redactor: Redactor) {
        self.store = store
        engine = DecisionEngine(store: store)
        self.redactor = redactor
    }

    func register(_ scope: RunScope) {
        runs.withLock { $0[Self.key(scope.goal, scope.task)] = (scope, false) }
    }

    func meter(_ goal: String) -> BudgetMeter? { meters.withLock { $0[goal] } }
    func setMeter(_ meter: BudgetMeter?, for goal: String) { meters.withLock { $0[goal] = meter } }

    func unregister(goal: String, task: String) {
        _ = runs.withLock { $0.removeValue(forKey: Self.key(goal, task)) }
    }

    static func key(_ goal: String, _ task: String) -> String { "\(goal)/\(task)" }

    public func sessionStarted(goal: String, task: String, sessionID: String) async {
        let known = runs.withLock { runs -> Bool in
            guard runs[Self.key(goal, task)] != nil else { return false }
            runs[Self.key(goal, task)]?.handshake = true
            return true
        }
        guard known else { return }
        let now = store.now()
        try? store.write { db in
            try db.execute(
                sql: "UPDATE sessions SET handshake_at = ? WHERE goal_id = ? AND task_id = ? AND state = 'running'",
                arguments: [now, goal, task])
        }
    }

    public func decide(_ request: DecisionRequest) async -> Decision {
        let now = store.now()
        let log = logPath(for: request).map { URL(filePath: $0) }
        do {
            // Kept in the run's session log for goal replay: the tool and its input, redacted.
            if let log {
                try SessionLog.append(
                    Self.askedKind,
                    payload: JSONValue.object(["tool": .string(request.tool), "input": request.input]).encodedString,
                    at: now, to: log, redactor: redactor)
            }
            let call = ToolCall(session: request.sessionID, tool: request.tool, input: request.input)
            guard let run = runs.withLock({ $0[Self.key(request.goal, request.task)] }) else {
                return .deny(reason: Denial.noHandshake.message)
            }
            let outcome = try await engine.decide(call, scope: run.scope, state: try state(request, run.handshake))
            if let log {
                try SessionLog.append(
                    Self.decidedKind,
                    payload: JSONValue.object(["tool": .string(request.tool), "rule": .string(outcome.rule)])
                        .encodedString,
                    at: now, to: log, redactor: redactor)
            }
            switch outcome {
            case .allow: return .allow
            case .deny(let denial, _): return .deny(reason: denial.message)
            case .ask:
                return try hold(request, outcome, scope: run.scope, now: now)
            }
        } catch {
            return .deny(reason: Denial.badRequest("HQ couldn't record the decision: \(error)").message)
        }
    }

    static let askedKind = "gate.asked"
    static let decidedKind = "gate.decided"

    /// The run's state as the gate sees it: a paused task (Pause or Emergency stop) is denied, and so is one whose
    /// goal is over its budget.
    func state(_ request: DecisionRequest, _ handshake: Bool) throws -> GateState {
        let task = try store.read { db in
            try TaskRecord.filter(Column("goal_id") == request.goal && Column("id") == request.task).fetchOne(db)
        }
        return GateState(
            handshake: handshake, paused: task?.taskState == .paused,
            overBudget: meter(request.goal)?.exceeded ?? false)
    }

    /// The session log of the run asking: the adapter knows only the CLI session id, so it is the task's
    /// running session.
    func logPath(for request: DecisionRequest) -> String? {
        try? store.read { db in
            try String.fetchOne(
                db,
                sql: """
                    SELECT log_path FROM sessions WHERE goal_id = ? AND task_id = ? AND state = 'running'
                    ORDER BY rowid DESC LIMIT 1
                    """, arguments: [request.goal, request.task])
        }
    }

    func hold(_ request: DecisionRequest, _ outcome: Outcome, scope: RunScope, now: Date) throws -> Decision {
        guard case .ask(let rule, let reason, let hash, let pattern) = outcome else { return .deny(reason: "") }
        let summary = redactor.redact(ApprovalText.summary(tool: request.tool, input: request.input, scope: scope))
        let preview = ApprovalText.preview(tool: request.tool, input: request.input).map(redactor.redact)
        let approval = try store.write { db -> ApprovalRecord in
            let count = try ApprovalRecord.filter(
                Column("goal_id") == request.goal && Column("task_id") == request.task
            )
            .fetchCount(db)
            var record = ApprovalRecord(
                id: "a-\(request.goal)-\(request.task)-\(count + 1)", sessionId: request.sessionID,
                goalId: request.goal, taskId: request.task, tool: request.tool, summary: summary, inputHash: hash,
                rule: reason, createdAt: now)
            record.ruleId = rule
            record.pattern = pattern
            record.preview = preview
            let files = LeftOutFiles.named(
                by: ToolCall(session: request.sessionID, tool: request.tool, input: request.input), scope: scope
            ).map { JSONValue.string($0.path) }
            if !files.isEmpty { record.files = JSONValue.array(files).encodedString }
            record.domains = Self.domains(rule: rule, request: request)
            try record.insert(db)
            return record
        }
        holds.withLock { $0[request.sessionID] = approval.id }
        return .hold(approvalID: approval.id)
    }

    /// The domains a network or install call needs, offered on its card; nil for every other rule.
    static func domains(rule: String, request: DecisionRequest) -> String? {
        guard ["bash:ask:network", "bash:ask:install"].contains(rule),
            let command = request.input["command"]?.stringValue
        else { return nil }
        let found = NetworkDomains.suggest(for: command)
        return found.isEmpty ? nil : JSONValue.array(found.map(JSONValue.string)).encodedString
    }

    /// Whether a call of this run's session is held for the owner.
    func isHeld(session: String) -> Bool { holds.withLock { $0[session] != nil } }

    /// The approval a run's session is waiting on, if one was created; clears it.
    func takeHold(session: String) -> String? {
        holds.withLock { $0.removeValue(forKey: session) }
    }
}

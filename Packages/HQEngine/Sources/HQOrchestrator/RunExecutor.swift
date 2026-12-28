import Foundation
import GRDB
import HQAdapters
import HQApprovals
import HQGit
import HQModel
import HQStore
import Synchronization

/// How one agent run ended, as the task pipeline sees it.
enum RunOutcome: Sendable, Equatable {
    case finished(text: String)
    /// The CLI returned an error result (other than a hold or a limit).
    case errored(text: String)
    /// No `result` before the process exited.
    case crashed(status: Int32)
    case held(approvalID: String)
    case limited(resetsAt: Date?)
    case handshakeFailed([String])
    /// The goal's budget ran out during the run; HQ stopped it.
    case overBudget
    /// The run sent nothing for too long; HQ stopped it.
    case silent

    /// Something went wrong in the run itself, not a wait or a limit.
    var isMishap: Bool {
        switch self {
        case .errored, .crashed, .handshakeFailed, .silent: true
        case .finished, .held, .limited, .overBudget: false
        }
    }
}

/// Starts one run through the adapter and turns its events into a `RunOutcome`, recording the session, usage
/// and coarse events.
struct RunExecutor: Sendable {
    let store: HQStore
    let adapter: any AgentAdapter
    let gate: OwnerGate
    let config: OrchestratorConfig
    let budget: BudgetMeter
    let live: LiveRuns

    struct Finished: Sendable {
        var outcome: RunOutcome
        var cliSessionID: String?
    }

    /// The request with HQ's session id and the CLI's limits filled in, and the gate's scope for it.
    func prepare(_ base: RunRequest) throws -> (RunRequest, RunScope) {
        let scope = scope(for: base)
        var request = base
        request.sessionID = base.sessionID ?? UUID().uuidString.lowercased()
        if base.limits == nil {
            var limits = limits(for: scope)
            let parts: [String?] =
                [limits.systemPrompt, Self.skillNote(Array(scope.skills).sorted(), fallbacks(for: base))]
                + (try memory(for: base))
            let isReading = BrainFence.isReadOnly(scope.tools)
            let fence = base.brain == .claudeCode ? nil : isReading ? BrainFence.readingNote : BrainFence.note
            if base.brain == .codex, isReading { try giveReading(to: &request) }
            limits.systemPrompt = (parts + [fence]).compactMap { $0 }.joined(separator: "\n\n")
            if limits.systemPrompt?.isEmpty == true { limits.systemPrompt = nil }
            request.limits = limits
            if base.brain == .claudeCode, let router = config.router, let work = base.work {
                let route = try router.route(base, work: work, cardModel: config.staff.cards[base.role]?.model)
                request.route = route
                request.limits?.model = route.model
                request.limits?.effort = route.effort
            }
        } else {
            request.limits = base.limits
        }
        if let session = base.resume?.sessionID, !CompanyRules.offlineRoles.contains(base.role) {
            // A network grant belongs to one CLI session: the resumed run gets it, a new run never does.
            request.limits?.allowedDomains = try networkGrants(session: session)
        }
        if var limits = request.limits {
            BrainFence.apply(to: &limits, on: base.brain)
            request.limits = limits
        }
        for folder in ["tmp", "docs", "notes"] {
            try FileManager.default.createDirectory(
                at: scratch(for: request).appending(path: folder, directoryHint: .isDirectory),
                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        return (request, scope)
    }

    func execute(_ base: RunRequest) async throws -> Finished {
        let (request, scope) = try prepare(base)
        let sessionRow = try open(request)
        gate.register(scope)
        defer { gate.unregister(goal: request.goal, task: request.task) }
        let run = adapter.start(request, gate: gate)
        try recordProcess(of: run, in: sessionRow)
        live.add(
            run,
            RunPulse(
                session: sessionRow.id, goal: request.goal, task: request.task, role: request.role,
                employee: request.employee ?? request.role, purpose: request.purpose, heard: store.now()))
        defer { live.remove(goal: request.goal, task: request.task) }
        let watch = SilenceWatch(
            limit: request.purpose == .plan ? config.timeouts.planSilence : nil, clock: config.watchClock,
            stop: { run.stop() })
        defer { watch.end() }
        var observer = RunObserver(
            check: HandshakeVerifier(expectedTools: scope.tools, brain: request.brain).start(), budget: budget,
            brain: request.brain, allowed: scope.tools)
        for await event in run.events {
            watch.heard()
            // What a private file says stays out of HQ's logs: only that something was read is kept.
            try record(scope.allowedFiles.isEmpty ? event : event.withoutWords, to: sessionRow)
            live.hear(
                event, goal: request.goal, task: request.task, held: gate.isHeld(session: run.sessionID),
                at: store.now())
            if case .rateLimit(let limit) = event, request.brain == .claudeCode { try config.router?.observe(limit) }
            let hadSession = observer.cliSessionID != nil
            if observer.observe(event) { run.stop() }
            if !hadSession, let cli = observer.cliSessionID {
                // Kept at once, so a relaunch can resume a run that was killed mid-way.
                let id = sessionRow.id
                try store.write { db in
                    try db.execute(sql: "UPDATE sessions SET cli_session_id = ? WHERE id = ?", arguments: [cli, id])
                }
            }
            if case .exited(let status) = event, observer.outcome == nil {
                observer.outcome = classify(
                    result: observer.result, limit: observer.limit, status: status, session: run.sessionID)
            }
        }
        if watch.fired, observer.result == nil { observer.outcome = .silent }
        let final = observer.outcome ?? .crashed(status: -1)
        try record(request, sessionRow, final, observer)
        return Finished(outcome: final, cliSessionID: observer.cliSessionID ?? run.sessionID)
    }

    /// The run's session row, and the events that say what started and on which model.
    func open(_ request: RunRequest) throws -> SessionRecord {
        let now = store.now()
        let routeJSON = try request.route.map { String(bytes: try JSONEncoder().encode($0), encoding: .utf8) } ?? nil
        let sessionRow = try store.write { db -> SessionRecord in
            let count = try SessionRecord.filter(Column("goal_id") == request.goal && Column("task_id") == request.task)
                .fetchCount(db)
            let id = "s-\(request.goal)-\(request.task)-\(count + 1)"
            var row = SessionRecord(
                id: id, goalId: request.goal, taskId: request.task, purpose: request.purpose.rawValue,
                attempt: request.attempt, resumed: request.resume != nil, startedAt: now)
            row.routeJson = routeJSON
            row.brain = request.brain
            row.employeeId = request.employee ?? request.role
            row.logPath = SessionLog.url(store.paths, goal: request.goal, session: id).path
            try row.insert(db)
            return row
        }
        try event(request, sessionRow.id, "run.started", ["purpose": .string(request.purpose.rawValue)])
        if let route = request.route {
            try event(
                request, sessionRow.id, "run.routed",
                [
                    "tier": .string(route.tier.rawValue), "model": .string(route.model),
                    "effort": .string(route.effort?.rawValue ?? ""), "reason": .string(route.reason),
                ])
        }
        let missing = fallbacks(for: request)
        if !missing.isEmpty, request.resume == nil {
            try event(
                request, sessionRow.id, "skill.fallback",
                ["role": .string(request.role), "skills": .string(missing.joined(separator: ", "))])
        }
        return sessionRow
    }

    /// The domains the owner allowed for this CLI session, unrevoked (Emergency stop revokes them).
    func networkGrants(session: String) throws -> [String] {
        try store.read { db in
            try String.fetchAll(
                db,
                sql: """
                    SELECT DISTINCT match FROM grants
                    WHERE kind = 'network' AND session_id = ? AND revoked_at IS NULL ORDER BY match
                    """, arguments: [session])
        }
    }

    /// Stored before the first event, so a relaunch can find and stop a surviving process.
    func recordProcess(of run: AgentRun, in session: SessionRecord) throws {
        guard let process = run.process else { return }
        var row = session
        row.pid = Int(process.pid)
        row.pgid = Int(process.pgid)
        row.processStart = process.startTime
        row.tokenHash = run.tokenHash
        let stored = row
        try store.write { db in try stored.update(db) }
    }

    func classify(result: RunResult?, limit: RateLimit?, status: Int32, session: String) -> RunOutcome {
        if let approval = gate.takeHold(session: session) { return .held(approvalID: approval) }
        if let limit {
            return .limited(resetsAt: limit.resetsAt ?? PlanLimit.reset(in: limit.kind, after: store.now()))
        }
        guard let result else { return .crashed(status: status) }
        return result.isError ? .errored(text: result.text ?? result.subtype) : .finished(text: result.text ?? "")
    }

    func record(_ request: RunRequest, _ session: SessionRecord, _ outcome: RunOutcome, _ tally: RunObserver)
        throws
    {
        let result = tally.result
        let toolCalls = tally.toolCalls
        let cliSessionID = tally.cliSessionID
        let now = store.now()
        var row = try store.read { db in try SessionRecord.fetchOne(db, key: session.id) } ?? session
        row.cliSessionId = cliSessionID
        row.endedAt = now
        row.state = if case .crashed = outcome { "crashed" } else { "ended" }
        // A run that was stopped never says its total: its messages' counts stand in.
        let usage = result?.usage ?? tally.heard
        var usageRow = UsageRecord(
            timestamp: now, goalId: request.goal, sessionId: session.id, inputTokens: usage.input,
            outputTokens: usage.output, cacheWriteTokens: usage.cacheWrite, cacheReadTokens: usage.cacheRead,
            toolCalls: toolCalls)
        usageRow.employeeId = request.employee ?? request.role
        let (stored, spent) = (row, usageRow)
        try store.write { db in
            try stored.update(db)
            var usage = spent
            try usage.insert(db)
        }
        var payload: [String: JSONValue] = ["outcome": .string(Self.name(outcome)), "role": .string(request.role)]
        if outcome.isMishap { payload["mishap"] = .bool(true) }
        if case .errored(let text) = outcome { payload["detail"] = .string(String(text.prefix(500))) }
        try event(request, session.id, "run.ended", payload)
    }

    /// Every stream event goes to the run's session log (redacted), so a goal can be exported and replayed.
    func record(_ event: AgentEvent, to session: SessionRecord) throws {
        guard let path = session.logPath else { return }
        let payload = String(bytes: try JSONEncoder().encode(event), encoding: .utf8) ?? "{}"
        try SessionLog.append(
            Self.agentEventKind, payload: payload, at: store.now(), to: URL(filePath: path), redactor: store.redactor)
    }

    static let agentEventKind = "agent.event"

    func event(_ request: RunRequest, _ session: String, _ kind: String, _ payload: [String: JSONValue]) throws {
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: kind, payload: JSONValue.object(payload).encodedString,
                goalId: request.goal, taskId: request.task, sessionId: session,
                employeeId: request.employee ?? request.role))
    }

    static func name(_ outcome: RunOutcome) -> String {
        switch outcome {
        case .finished: "finished"
        case .errored: "errored"
        case .crashed(let status): "crashed (\(status))"
        case .held(let approval): "held for \(approval)"
        case .limited: "usage limit"
        case .handshakeFailed: "safety hooks failed"
        case .overBudget: "over budget"
        case .silent: "went silent"
        }
    }
}

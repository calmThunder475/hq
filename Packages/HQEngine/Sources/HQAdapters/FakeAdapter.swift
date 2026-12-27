import Foundation
import HQGit
import HQModel
import Synchronization

/// Plays scripted runs on the engine clock. It goes through the same `StreamParser` as the real adapter, calls
/// the real `ApprovalGate` at `decide` steps, and writes and commits files like an agent would.
public struct FakeAdapter: AgentAdapter {
    public let scenario: Scenario
    let clock: any EngineClock
    let parser: StreamParser
    let git: Git?
    /// How many requests fitted each run so far, for `Match.occurrence`.
    let seen = SeenCounts()

    final class SeenCounts: Sendable {
        let counts = Mutex<[Int: Int]>([:])
    }

    public init(scenario: Scenario, clock: any EngineClock, redactor: Redactor, git: Git? = nil) {
        self.scenario = scenario
        self.clock = clock
        parser = StreamParser(redactor: redactor)
        self.git = git
    }

    /// Deterministic: the same request always gets the same session id.
    public static func sessionID(for request: RunRequest) -> String {
        request.resume?.sessionID
            ?? "fake-\(request.goal)-\(request.task)-\(request.purpose.rawValue)-\(request.attempt)"
    }

    public func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        let sessionID = Self.sessionID(for: request)
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        let player = Player(
            adapter: self, request: request, sessionID: sessionID, gate: gate, continuation: continuation)
        let task = Task { await player.play() }
        continuation.onTermination = { _ in task.cancel() }
        return AgentRun(sessionID: sessionID, events: events) { task.cancel() }
    }

    struct Player: Sendable {
        let adapter: FakeAdapter
        let request: RunRequest
        let sessionID: String
        let gate: any ApprovalGate
        let continuation: AsyncStream<AgentEvent>.Continuation

        func play() async {
            let picked = adapter.seen.counts.withLock { adapter.scenario.script(for: request, seen: &$0) }
            guard let script = picked else {
                emit(Self.result(error: true, subtype: "error_during_execution", text: noMatch, sessionID: sessionID))
                return finish(1)
            }
            await gate.sessionStarted(goal: request.goal, task: request.task, sessionID: sessionID)
            let start = adapter.clock.now()
            for step in script.steps {
                do {
                    try await adapter.clock.sleep(until: start.addingTimeInterval(Double(step.atMs) / 1000))
                } catch {
                    return finish(143)  // stopped: SIGTERM's status
                }
                if let exit = step.exit { return finish(exit) }
                do {
                    guard try await perform(step) else { return finish(0) }
                } catch {
                    emit(
                        Self.result(
                            error: true, subtype: "error_during_execution", text: "\(error)", sessionID: sessionID))
                    return finish(1)
                }
            }
            finish(0)
        }

        var noMatch: String {
            "FakeAdapter: no run in scenario \(adapter.scenario.name) matches \(request.purpose.rawValue) "
                + "\(request.task) attempt \(request.attempt)"
        }

        /// Returns false when the run ends here (an approval holds or is denied).
        func perform(_ step: Scenario.Step) async throws -> Bool {
            if let event = step.event, case .object(let object) = fill(event) {
                var stamped = object
                if stamped["session_id"] != nil { stamped["session_id"] = .string(sessionID) }
                emit(.object(stamped))
            }
            if let write = step.write {
                // Scripts write only inside the working directory: no absolute paths, no `..`.
                let relative = placeholders(write.path)
                guard !relative.hasPrefix("/"), !relative.split(separator: "/").contains("..") else {
                    throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: relative])
                }
                let target = request.workingDirectory.appending(path: relative)
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(placeholders(write.text).utf8).write(to: target)
            }
            if let message = step.commit, let git = adapter.git {
                try git.run(["add", "-A"], in: request.workingDirectory)
                // --allow-empty: a rework run may write the same content again.
                try git.run(
                    ["commit", "-q", "--allow-empty", "-m", placeholders(message)], in: request.workingDirectory)
            }
            if let decide = step.decide {
                let decision = await gate.decide(
                    DecisionRequest(
                        goal: request.goal, task: request.task, sessionID: sessionID, tool: decide.tool,
                        input: fill(decide.input)))
                switch decision {
                case .allow: return true
                case .deny(let reason):
                    emit(Self.denied(tool: decide.tool, reason: reason, sessionID: sessionID))
                    emit(Self.toolError("PreToolUse:\(decide.tool) hook error: \(reason)"))
                    emit(Self.result(error: true, subtype: "error_during_execution", text: nil, sessionID: sessionID))
                    return false
                case .hold:
                    // The shapes from spike run 6: the hook's message comes back as a tool error and the turn ends.
                    emit(Self.toolError("PreToolUse:\(decide.tool) hook error: \(Self.holdMessage)"))
                    emit(Self.result(error: true, subtype: "error_during_execution", text: nil, sessionID: sessionID))
                    return false
                }
            }
            return true
        }

        func emit(_ object: JSONValue) {
            guard case .object(let fields) = object else { return }
            for event in adapter.parser.parse(fields) { continuation.yield(event) }
        }

        func finish(_ status: Int32) {
            continuation.yield(.exited(status: status))
            continuation.finish()
        }

        func placeholders(_ text: String) -> String {
            text.replacingOccurrences(of: "{{goal}}", with: request.goal)
                .replacingOccurrences(of: "{{task}}", with: request.task)
                .replacingOccurrences(of: "{{session_id}}", with: sessionID)
                .replacingOccurrences(of: "{{cwd}}", with: request.workingDirectory.path)
                .replacingOccurrences(of: "{{note}}", with: request.resume?.note ?? "")
        }

        func fill(_ value: JSONValue) -> JSONValue {
            switch value {
            case .string(let text): .string(placeholders(text))
            case .array(let items): .array(items.map(fill))
            case .object(let fields): .object(fields.mapValues(fill))
            default: value
            }
        }

        static func result(error: Bool, subtype: String, text: String?, sessionID: String) -> JSONValue {
            var fields: [String: JSONValue] = [
                "type": "result", "subtype": .string(subtype), "is_error": .bool(error), "num_turns": 1,
                "session_id": .string(sessionID),
                "usage": ["input_tokens": 0, "output_tokens": 0],
            ]
            if let text { fields["result"] = .string(text) }
            return .object(fields)
        }

        /// What `hq-hook` returns while an approval waits (spike run 6).
        static let holdMessage = "Waiting for owner approval. Stop and end your turn now."

        static func toolError(_ message: String) -> JSONValue {
            [
                "type": "user",
                "message": [
                    "role": "user",
                    "content": [
                        ["type": "tool_result", "tool_use_id": "fake", "content": .string(message), "is_error": true]
                    ],
                ],
            ]
        }

        static func denied(tool: String, reason: String, sessionID: String) -> JSONValue {
            [
                "type": "system", "subtype": "permission_denied", "tool_name": .string(tool),
                "decision_reason": .string(reason), "session_id": .string(sessionID),
            ]
        }
    }
}

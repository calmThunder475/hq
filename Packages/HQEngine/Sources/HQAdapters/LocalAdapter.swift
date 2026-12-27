import Foundation
import HQModel
import Synchronization

/// Runs a task on a local model: HQ asks the runner on this Mac, carries out the few tools the model may ask for, and
/// sends back what they gave, until the model answers in words. Each tool goes through HQ's gate like Claude Code's do.
public struct LocalAdapter: AgentAdapter {
    public let runner: LocalRunner
    public let model: String
    public let redactor: Redactor
    /// The most questions to the model in one run.
    public var maxTurns = 60
    /// Room for the conversation; the runner's own default is too small for a task.
    public var context = 32_768
    private let talks = Talks()

    public init(runner: LocalRunner, model: String, redactor: Redactor) {
        (self.runner, self.model, self.redactor) = (runner, model, redactor)
    }

    /// The last few conversations, so a task that waited for an answer goes on in its own. After a relaunch it starts
    /// again with its notes.
    final class Talks: Sendable {
        private let kept = Mutex<[(id: String, messages: [JSONValue])]>([])
        subscript(_ id: String) -> [JSONValue]? { kept.withLock { $0.first { $0.id == id }?.messages } }
        func keep(_ id: String, _ messages: [JSONValue]) {
            kept.withLock {
                $0.removeAll { $0.id == id }
                $0.append((id, messages))
                if $0.count > 20 { $0.removeFirst() }
            }
        }
    }

    public func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        let session = request.resume?.sessionID ?? request.sessionID ?? UUID().uuidString.lowercased()
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        let run = LocalRun(adapter: self, request: request, session: session, gate: gate, events: continuation)
        let task = Task { await run.go() }
        continuation.onTermination = { _ in task.cancel() }
        return AgentRun(sessionID: session, events: events) { task.cancel() }
    }

    func talk(_ id: String) -> [JSONValue]? { talks[id] }
    func keep(_ id: String, _ messages: [JSONValue]) { talks.keep(id, messages) }
}

/// What the runner answers to one question.
struct LocalReply: Decodable {
    struct Message: Decodable {
        var content: String?
        var toolCalls: [LocalCall]?
    }
    var message: Message
    var promptEvalCount: Int?
    var evalCount: Int?
    var remoteHost: String?
}

struct LocalCall: Decodable {
    struct Function: Decodable {
        var name: String
        var arguments: [String: JSONValue]?
    }
    var function: Function
}

private struct LocalRun {
    let adapter: LocalAdapter
    let request: RunRequest
    let session: String
    let gate: any ApprovalGate
    let events: AsyncStream<AgentEvent>.Continuation

    private var tools: LocalTools {
        LocalTools(folder: request.workingDirectory, limits: request.limits ?? RunLimits(tools: []))
    }

    func go() async {
        var usage = TokenUsage.zero, turns = 0
        do {
            var messages = try opening()
            await gate.sessionStarted(goal: request.goal, task: request.task, sessionID: session)
            events.yield(
                .initialized(
                    SessionInfo(
                        sessionID: session, model: adapter.model, tools: tools.offered.map(\.name),
                        permissionMode: Brain.local.rawValue, sandboxEnabled: nil, mcpServers: [])))
            while turns < adapter.maxTurns {
                turns += 1
                let reply = try await ask(messages)
                let used = TokenUsage(
                    input: reply.promptEvalCount ?? 0, output: reply.evalCount ?? 0, cacheWrite: 0, cacheRead: 0)
                usage += used
                events.yield(.usage(message: "\(session)-\(turns)", used))
                let text = adapter.redactor.redact(reply.message.content ?? "")
                let calls = reply.message.toolCalls ?? []
                messages.append(Self.message(reply.message))
                if !text.isEmpty { events.yield(.text(text)) }
                guard !calls.isEmpty else {
                    adapter.keep(session, messages)
                    return end(text, isError: false, usage, turns)
                }
                for (index, call) in calls.enumerated() {
                    let (answer, isHeld) = await carryOut(call.function, id: "\(turns)-\(index)")
                    messages.append(
                        .object([
                            "role": "tool", "tool_name": .string(call.function.name), "content": .string(answer),
                        ]))
                    if isHeld {
                        adapter.keep(session, messages)
                        return end("Waiting for the owner.", isError: false, usage, turns)
                    }
                }
                try Task.checkCancellation()
            }
            end("It didn't finish in \(adapter.maxTurns) steps.", isError: true, usage, turns)
        } catch is CancellationError {
            finish(143)
        } catch {
            if Task.isCancelled { return finish(143) }
            end(adapter.redactor.redact("\(error)"), isError: true, usage, turns)
        }
    }

    private func opening() throws -> [JSONValue] {
        if let resume = request.resume {
            guard let earlier = adapter.talk(resume.sessionID) else {
                throw LocalModelError.refused("that conversation is gone")
            }
            return earlier + [Self.message("user", resume.note)]
        }
        let system = request.limits?.systemPrompt.map { [Self.message("system", $0)] } ?? []
        return system + [Self.message("user", request.prompt)]
    }

    private func ask(_ messages: [JSONValue]) async throws -> LocalReply {
        let reply: LocalReply = try await adapter.runner.post(
            "api/chat",
            [
                "model": .string(adapter.model), "messages": .array(messages), "stream": false,
                "tools": tools.described, "options": .object(["num_ctx": .number(Double(adapter.context))]),
            ], seconds: 1_200)
        // The runner passed it on to a server: that isn't a local model, whatever it is called.
        guard (reply.remoteHost ?? "").isEmpty else { throw LocalModelError.refused("this model isn't on this Mac") }
        return reply
    }

    /// One tool: the fence first, then HQ's gate, then the tool itself.
    private func carryOut(_ call: LocalCall.Function, id: String) async -> (String, isHeld: Bool) {
        let given = call.arguments ?? [:], path = given["path"]?.stringValue ?? ""
        guard let tool = LocalTools.Tool(rawValue: call.name), tools.offered.contains(tool) else {
            return ("There is no tool called \(call.name).", false)
        }
        events.yield(.toolStart(id: id, name: tool.name, summary: adapter.redactor.redact(String(path.prefix(200)))))
        func answer(_ text: String, isError: Bool) -> String {
            let shown = adapter.redactor.redact(text)
            events.yield(
                .toolResult(id: id, isError: isError, summary: String(shown.prefix(StreamParser.summaryLimit))))
            return shown
        }
        do {
            let file = try tools.place(path, writing: tool.writes)
            var input: [String: JSONValue] = [
                tool == .listFiles || tool == .search ? "path" : "file_path": .string(file.path)
            ]
            switch tool {
            case .listFiles: input["pattern"] = "**/*"
            case .search: input["pattern"] = given["text"]
            case .writeFile: input["content"] = given["content"]
            case .editFile: (input["old_string"], input["new_string"]) = (given["old_text"], given["new_text"])
            case .readFile: break
            }
            let asked = DecisionRequest(
                goal: request.goal, task: request.task, sessionID: session, tool: tool.name, input: .object(input))
            switch await gate.decide(asked) {
            case .allow: return (answer(try tools.use(tool, given, at: file), isError: false), false)
            case .deny(let reason):
                events.yield(.permissionDenied(tool: tool.name, reason: reason))
                return (answer(reason, isError: true), false)
            case .hold: return (answer("HQ asked the owner about this.", isError: true), true)
            }
        } catch {
            let why = (error as? LocalTools.Refusal)?.description ?? error.localizedDescription
            return (answer(why, isError: true), false)
        }
    }

    private static func message(_ role: String, _ text: String) -> JSONValue {
        .object(["role": .string(role), "content": .string(text)])
    }

    private static func message(_ said: LocalReply.Message) -> JSONValue {
        var message: [String: JSONValue] = ["role": "assistant", "content": .string(said.content ?? "")]
        if let calls = said.toolCalls {
            message["tool_calls"] = .array(
                calls.map {
                    let function: [String: JSONValue] = [
                        "name": .string($0.function.name), "arguments": .object($0.function.arguments ?? [:]),
                    ]
                    return .object(["function": .object(function)])
                })
        }
        return .object(message)
    }

    private func end(_ text: String, isError: Bool, _ usage: TokenUsage, _ turns: Int) {
        events.yield(
            .result(
                RunResult(
                    subtype: isError ? "error_during_execution" : "success", isError: isError, text: text, usage: usage,
                    numTurns: turns, sessionID: session)))
        finish(isError ? 1 : 0)
    }

    private func finish(_ status: Int32) {
        events.yield(.exited(status: status))
        events.finish()
    }
}

import Foundation
import HQModel
import Synchronization

/// Turns a CLI's output into `AgentEvent`s, one line at a time.
public protocol LineParser: Sendable {
    var redactor: Redactor { get }
    func parse(line: String) -> [AgentEvent]
}

extension StreamParser: LineParser {}

extension LineParser {
    /// The line as a JSON object, or what to report instead: nothing for an empty line.
    static func object(_ line: String) -> Result<[String: JSONValue], NotJSON> {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("{"),
            case .object(let object)? = try? JSONDecoder().decode(
                JSONValue.self, from: Data(trimmed.utf8))
        else { return .failure(NotJSON(isEmpty: trimmed.isEmpty)) }
        return .success(object)
    }
}

struct NotJSON: Error {
    let isEmpty: Bool
    var events: [AgentEvent] { isEmpty ? [] : [.unknown("not-json")] }
}

/// `codex exec --json` (codex-rs/exec/src/exec_events.rs). Its last event has no text, so the parser keeps the last
/// message; one parser serves one run.
public final class CodexParser: LineParser {
    public let redactor: Redactor
    private let base: StreamParser
    private let state = Mutex(State())

    private struct State {
        var session: String?
        var last: String?
    }

    public init(redactor: Redactor) {
        self.redactor = redactor
        base = StreamParser(redactor: redactor)
    }

    public func parse(line: String) -> [AgentEvent] {
        let object: [String: JSONValue]
        switch Self.object(line) {
        case .success(let found): object = found
        case .failure(let problem): return problem.events
        }
        let type = object["type"]?.stringValue ?? "?"
        switch type {
        case "thread.started":
            let id = object["thread_id"]?.stringValue ?? ""
            state.withLock { $0.session = id }
            // Codex reports neither its tools nor its fence, and HQ doesn't claim them for it.
            return [
                .initialized(
                    SessionInfo(
                        sessionID: id, model: "", tools: [], permissionMode: "codex", sandboxEnabled: nil,
                        mcpServers: []))
            ]
        case "turn.started": return [.other(type)]
        case "turn.completed": return [.result(result(usage: object["usage"]?.objectValue ?? [:], problem: nil))]
        case "turn.failed", "error":
            let error = object["error"]?.objectValue ?? object
            let problem = error["message"]?.stringValue ?? "Codex failed"
            return PlanLimit.events(problem) + [.result(result(usage: [:], problem: problem))]
        case "item.started", "item.updated", "item.completed":
            return item(object["item"]?.objectValue ?? [:], phase: String(type.dropFirst(5)))
        default: return [.unknown(type)]
        }
    }

    private func result(usage: [String: JSONValue], problem: String?) -> RunResult {
        let (session, last) = state.withLock { ($0.session, $0.last) }
        func count(_ key: String) -> Int { usage[key]?.intValue ?? 0 }
        let read = count("cached_input_tokens"), write = count("cache_write_input_tokens")
        return RunResult(
            subtype: problem == nil ? "success" : "error_during_execution", isError: problem != nil,
            text: problem.map(redactor.redact) ?? last,
            // The input count includes what came from the cache.
            usage: TokenUsage(
                input: max(0, count("input_tokens") - read - write), output: count("output_tokens"),
                cacheWrite: write, cacheRead: read),
            numTurns: 1, sessionID: session)
    }

    private func item(_ item: [String: JSONValue], phase: String) -> [AgentEvent] {
        let id = item["id"]?.stringValue ?? "", type = item["type"]?.stringValue ?? "?"
        let failed = ["failed", "declined"].contains(item["status"]?.stringValue)
        switch (type, phase) {
        case ("agent_message", "completed"):
            let text = redactor.redact(item["text"]?.stringValue ?? "")
            state.withLock { $0.last = text }
            return [.text(text)]
        case ("command_execution", "started"):
            return [.toolStart(id: id, name: "Bash", summary: base.summary(tool: "Bash", input: item))]
        case ("command_execution", "completed"):
            let output = base.redact(item["aggregated_output"]?.stringValue ?? "")
            return [.toolResult(id: id, isError: failed, summary: output)]
        case ("file_change", "completed"):
            // It comes once, when the change is made or refused.
            let paths = item["changes"]?.arrayValue?.compactMap { $0.objectValue?["path"]?.stringValue } ?? []
            let files = base.redact(paths.joined(separator: ", "))
            return [
                .toolStart(id: id, name: "Edit", summary: files), .toolResult(id: id, isError: failed, summary: files),
            ]
        case ("web_search", "started"):
            return [.toolStart(id: id, name: "WebSearch", summary: base.summary(tool: "WebSearch", input: item))]
        case ("web_search", "completed"): return [.toolResult(id: id, isError: false, summary: "")]
        case ("mcp_tool_call", "started"):
            let tool = [item["server"], item["tool"]].compactMap { $0?.stringValue }.joined(separator: "__")
            return [.toolStart(id: id, name: "mcp__\(tool)", summary: tool)]
        case ("mcp_tool_call", "completed"): return [.toolResult(id: id, isError: failed, summary: "")]
        case ("error", _):
            return [.informational(tag: "codex", text: base.redact(item["message"]?.stringValue ?? ""))]
        default: return [Self.knownItems.contains(type) ? .other("item/\(type)") : .unknown("item/\(type)")]
        }
    }

    /// Items HQ knows and doesn't act on in some or all phases.
    static let knownItems: Set<String> = [
        "agent_message", "reasoning", "command_execution", "file_change", "mcp_tool_call", "tool_call",
        "function_call_output", "hook_prompt", "sub_agent_activity", "collab_tool_call", "web_search", "todo_list",
    ]
}

/// `gemini --output-format stream-json` (packages/core/src/output/types.ts). Messages come in pieces, so the parser
/// puts them together; one parser serves one run.
public final class GeminiParser: LineParser {
    public let redactor: Redactor
    private let base: StreamParser
    private let state = Mutex(State())

    private struct State {
        var session: String?
        var pieces = ""
        var last: String?
    }

    /// Gemini's tools by the names the office knows.
    static let names = [
        "run_shell_command": "Bash", "read_file": "Read", "read_many_files": "Read", "write_file": "Write",
        "replace": "Edit", "glob": "Glob", "list_directory": "Glob", "grep_search": "Grep",
        "google_web_search": "WebSearch", "web_fetch": "WebFetch",
    ]

    public init(redactor: Redactor) {
        self.redactor = redactor
        base = StreamParser(redactor: redactor)
    }

    public func parse(line: String) -> [AgentEvent] {
        let object: [String: JSONValue]
        switch Self.object(line) {
        case .success(let found): object = found
        case .failure(let problem): return problem.events
        }
        let type = object["type"]?.stringValue ?? "?"
        guard type == "message" else { return finishMessage() + event(type, object) }
        guard object["role"]?.stringValue == "assistant" else { return finishMessage() }
        let content = object["content"]?.stringValue ?? "", isPiece = object["delta"]?.boolValue == true
        let before = isPiece ? [] : finishMessage()
        state.withLock { $0.pieces += content }
        return before + (isPiece ? [] : finishMessage())
    }

    /// The message so far, redacted as a whole: a key split over two pieces would slip through piece by piece.
    private func finishMessage() -> [AgentEvent] {
        let text = state.withLock { state in
            defer { state.pieces = "" }
            return state.pieces
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let clean = redactor.redact(text)
        state.withLock { $0.last = clean }
        return [.text(clean)]
    }

    private func event(_ type: String, _ object: [String: JSONValue]) -> [AgentEvent] {
        switch type {
        case "init":
            let id = object["session_id"]?.stringValue ?? ""
            state.withLock { $0.session = id }
            return [
                .initialized(
                    SessionInfo(
                        sessionID: id, model: object["model"]?.stringValue ?? "", tools: [], permissionMode: "gemini",
                        sandboxEnabled: nil, mcpServers: []))
            ]
        case "tool_use":
            let tool = object["tool_name"]?.stringValue ?? "", name = Self.names[tool] ?? tool
            return [
                .toolStart(
                    id: object["tool_id"]?.stringValue ?? "", name: name,
                    summary: base.summary(tool: name, input: object["parameters"]?.objectValue ?? [:]))
            ]
        case "tool_result":
            let text = object["error"]?.objectValue?["message"]?.stringValue ?? object["output"]?.stringValue ?? ""
            return [
                .toolResult(
                    id: object["tool_id"]?.stringValue ?? "", isError: object["status"]?.stringValue != "success",
                    summary: base.redact(text))
            ]
        case "error":
            return [.informational(tag: "gemini", text: base.redact(object["message"]?.stringValue ?? ""))]
        case "result":
            let error = object["error"]?.objectValue
            let problem = [error?["type"]?.stringValue, error?["message"]?.stringValue].compactMap(\.self)
            return PlanLimit.events(problem.joined(separator: " ")) + [.result(result(object))]
        default: return [.unknown(type)]
        }
    }

    private func result(_ object: [String: JSONValue]) -> RunResult {
        let (session, last) = state.withLock { ($0.session, $0.last) }
        let stats = object["stats"]?.objectValue ?? [:], isError = object["status"]?.stringValue != "success"
        let cached = stats["cached"]?.intValue ?? 0
        let problem = object["error"]?.objectValue?["message"]?.stringValue.map(redactor.redact)
        return RunResult(
            subtype: isError ? "error_during_execution" : "success", isError: isError,
            text: isError ? problem ?? last : last,
            usage: TokenUsage(
                input: max(0, (stats["input_tokens"]?.intValue ?? 0) - cached),
                output: stats["output_tokens"]?.intValue ?? 0, cacheWrite: 0, cacheRead: cached),
            numTurns: 1, sessionID: session)
    }
}

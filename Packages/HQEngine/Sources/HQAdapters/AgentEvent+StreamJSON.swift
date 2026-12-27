import Foundation
import HQModel

extension AgentEvent {
    /// The stream-json line that `StreamParser` reads back as this event: the inverse of the parser, used to
    /// replay a recorded goal on the FakeAdapter. `exited` has no line (it is the process ending).
    public func streamJSON(sessionID: String = "replay") -> JSONValue? {
        let session = JSONValue.string(sessionID)
        switch self {
        case .hookResponse, .initialized, .permissionDenied, .informational: return systemJSON(session)
        case .text, .toolStart, .toolResult: return messageJSON(session)
        case .rateLimit(let limit): return Self.rateLimitJSON(limit, session)
        case .result(let result): return Self.resultJSON(result, session)
        case .usage(let id, let usage):
            return .object([
                "type": "assistant", "session_id": session,
                "message": .object(["id": .string(id), "content": .array([]), "usage": Self.tokensJSON(usage)]),
            ])
        case .exited: return nil
        case .other(let key), .unknown(let key): return Self.typedJSON(key, session)
        }
    }

    func systemJSON(_ session: JSONValue) -> JSONValue? {
        var object: [String: JSONValue] = ["type": "system", "session_id": session]
        switch self {
        case .hookResponse(let event, let exitCode):
            object["subtype"] = "hook_response"
            object["hook_event"] = .string(event)
            object["exit_code"] = .number(Double(exitCode))
        case .initialized(let info):
            object["subtype"] = "init"
            object["session_id"] = .string(info.sessionID)
            object["model"] = .string(info.model)
            object["tools"] = .array(info.tools.map { .string($0) })
            object["permissionMode"] = .string(info.permissionMode)
            object["mcp_servers"] = .array(info.mcpServers.map { .object(["name": .string($0)]) })
            if let sandbox = info.sandboxEnabled { object["sandbox_enabled"] = .bool(sandbox) }
        case .permissionDenied(let tool, let reason):
            object["subtype"] = "permission_denied"
            object["tool_name"] = .string(tool)
            object["decision_reason"] = .string(reason)
        case .informational(let tag, let text):
            object["subtype"] = "informational"
            object["tag"] = .string(tag)
            object["content"] = .string(text)
        default: return nil
        }
        return .object(object)
    }

    func messageJSON(_ session: JSONValue) -> JSONValue? {
        switch self {
        case .text(let text):
            return Self.message("assistant", ["type": "text", "text": .string(text)], session)
        case .toolStart(let id, let name, let summary):
            let input: [String: JSONValue] = summary == name ? [:] : [Self.inputKey(name): .string(summary)]
            return Self.message(
                "assistant", ["type": "tool_use", "id": .string(id), "name": .string(name), "input": .object(input)],
                session)
        case .toolResult(let id, let isError, let summary):
            return Self.message(
                "user",
                [
                    "type": "tool_result", "tool_use_id": .string(id), "content": .string(summary),
                    "is_error": .bool(isError),
                ], session)
        default: return nil
        }
    }

    static func rateLimitJSON(_ limit: RateLimit, _ session: JSONValue) -> JSONValue {
        var info: [String: JSONValue] = ["status": .string(limit.status)]
        if let resets = limit.resetsAt { info["resetsAt"] = .number(resets.timeIntervalSince1970) }
        if let kind = limit.kind { info["rateLimitType"] = .string(kind) }
        if let used = limit.utilization { info["utilization"] = .number(used) }
        return .object(["type": "rate_limit_event", "rate_limit_info": .object(info), "session_id": session])
    }

    static func tokensJSON(_ usage: TokenUsage) -> JSONValue {
        .object([
            "input_tokens": .number(Double(usage.input)), "output_tokens": .number(Double(usage.output)),
            "cache_creation_input_tokens": .number(Double(usage.cacheWrite)),
            "cache_read_input_tokens": .number(Double(usage.cacheRead)),
        ])
    }

    static func resultJSON(_ result: RunResult, _ session: JSONValue) -> JSONValue {
        var object: [String: JSONValue] = [
            "type": "result", "subtype": .string(result.subtype), "is_error": .bool(result.isError),
            "num_turns": .number(Double(result.numTurns)),
            "session_id": result.sessionID.map { .string($0) } ?? session,
            "usage": tokensJSON(result.usage),
        ]
        if let text = result.text { object["result"] = .string(text) }
        return .object(object)
    }

    /// A known event HQ doesn't act on, or an unknown one: just its `type` (and `subtype`).
    static func typedJSON(_ key: String, _ session: JSONValue) -> JSONValue {
        let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
        var object: [String: JSONValue] = ["type": .string(parts.first ?? key), "session_id": session]
        if parts.count == 2 { object["subtype"] = .string(parts[1]) }
        if key == "system/hook_started" { object["hook_event"] = "SessionStart" }
        return .object(object)
    }

    /// The input field the parser's summary reads for this tool.
    static func inputKey(_ tool: String) -> String {
        switch tool {
        case "Write", "Edit", "MultiEdit", "Read", "NotebookEdit": "file_path"
        case "Grep", "Glob": "pattern"
        case "WebFetch": "url"
        case "WebSearch": "query"
        case "Skill": "skill"
        default: "command"
        }
    }

    static func message(_ role: String, _ block: [String: JSONValue], _ session: JSONValue) -> JSONValue {
        .object([
            "type": .string(role),
            "message": .object(["role": .string(role), "content": .array([.object(block)])]),
            "session_id": session,
        ])
    }
}

import Foundation
import HQModel

/// What `system/init` says about a session (the handshake checks these, eng review S3).
public struct SessionInfo: Sendable, Equatable, Codable {
    public var sessionID: String
    public var model: String
    public var tools: [String]
    public var permissionMode: String
    public var sandboxEnabled: Bool?
    public var mcpServers: [String]
}

/// Token counts from a `result` event, or one message's: the usage unit (eng review O6).
public struct TokenUsage: Sendable, Equatable, Codable {
    public var input: Int
    public var output: Int
    public var cacheWrite: Int
    public var cacheRead: Int

    public static let zero = TokenUsage(input: 0, output: 0, cacheWrite: 0, cacheRead: 0)
    public var total: Int { input + output + cacheWrite + cacheRead }

    public static func += (one: inout TokenUsage, two: TokenUsage) {
        one.input += two.input
        one.output += two.output
        one.cacheWrite += two.cacheWrite
        one.cacheRead += two.cacheRead
    }
}

/// A run's final `result` event.
public struct RunResult: Sendable, Equatable, Codable {
    /// `success`, `error_during_execution`, `error_max_turns`, …
    public var subtype: String
    public var isError: Bool
    public var text: String?
    public var usage: TokenUsage
    public var numTurns: Int
    public var sessionID: String?
}

/// A `rate_limit_event`. `status` other than `allowed` means the account is limited until `resetsAt`.
public struct RateLimit: Sendable, Equatable, Codable {
    public var status: String
    public var resetsAt: Date?
    public var kind: String?
    /// The share of the fullest usage window already spent (0 to 1), when the CLI says.
    public var utilization: Double?

    public var isLimited: Bool { status != "allowed" && status != "allowed_warning" }
}

/// One engine-level event from an agent run. Text fields are already redacted.
public enum AgentEvent: Sendable, Equatable, Codable {
    case hookResponse(event: String, exitCode: Int)
    case initialized(SessionInfo)
    case text(String)
    case toolStart(id: String, name: String, summary: String)
    case toolResult(id: String, isError: Bool, summary: String)
    case permissionDenied(tool: String, reason: String)
    case informational(tag: String, text: String)
    case rateLimit(RateLimit)
    case result(RunResult)
    /// What one message of the model used, by the message's id: a message in several parts says it each time.
    case usage(message: String, TokenUsage)
    /// The process ended. A run with no `result` before this crashed.
    case exited(status: Int32)
    /// A known event type HQ doesn't act on (`system/thinking_tokens`, `tool_progress`, `system/hook_started`).
    case other(String)
    /// A type HQ has never seen: the "?" state, and a canary failure in strict mode.
    case unknown(String)

    /// Every `type` or `type/subtype` recorded in the claude 2.1.353 fixtures.
    public static let knownTypes: Set<String> = [
        "system/hook_started", "system/hook_response", "system/init", "system/thinking_tokens",
        "system/informational", "system/permission_denied", "assistant", "user", "rate_limit_event",
        "tool_progress", "result/success", "result/error_during_execution",
    ]
}

/// Turns `claude -p --output-format stream-json` lines into `AgentEvent`s.
public struct StreamParser: Sendable {
    public let redactor: Redactor
    public static let summaryLimit = 200

    public init(redactor: Redactor) { self.redactor = redactor }

    /// The event type key: `type`, or `type/subtype` when there is a subtype.
    public static func typeKey(_ object: [String: JSONValue]) -> String {
        let type = object["type"]?.stringValue ?? "?"
        if let subtype = object["subtype"]?.stringValue { return "\(type)/\(subtype)" }
        return type
    }

    public func parse(line: String) -> [AgentEvent] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
            case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data)
        else { return trimmed.isEmpty ? [] : [.unknown("not-json")] }
        return parse(object)
    }

    public func parse(_ object: [String: JSONValue]) -> [AgentEvent] {
        let key = Self.typeKey(object)
        switch key {
        case "system/hook_response":
            return [
                .hookResponse(
                    event: object["hook_event"]?.stringValue ?? "", exitCode: object["exit_code"]?.intValue ?? -1)
            ]
        case "system/init":
            return [
                .initialized(
                    SessionInfo(
                        sessionID: object["session_id"]?.stringValue ?? "",
                        model: object["model"]?.stringValue ?? "",
                        tools: object["tools"]?.arrayValue?.compactMap(\.stringValue) ?? [],
                        permissionMode: object["permissionMode"]?.stringValue ?? "",
                        sandboxEnabled: object["sandbox_enabled"]?.boolValue,
                        mcpServers: object["mcp_servers"]?.arrayValue?.compactMap {
                            $0.stringValue ?? $0.objectValue?["name"]?.stringValue
                        } ?? []))
            ]
        case "assistant": return assistant(object)
        case "user": return toolResults(object)
        case "system/permission_denied":
            return [
                .permissionDenied(
                    tool: object["tool_name"]?.stringValue ?? "",
                    reason: redact(object["decision_reason"]?.stringValue ?? ""))
            ]
        case "system/informational":
            return [
                .informational(
                    tag: object["tag"]?.stringValue ?? "", text: redact(object["content"]?.stringValue ?? ""))
            ]
        case "rate_limit_event":
            let info = object["rate_limit_info"]?.objectValue ?? [:]
            return [
                .rateLimit(
                    RateLimit(
                        status: info["status"]?.stringValue ?? "",
                        resetsAt: info["resetsAt"]?.doubleValue.map { Date(timeIntervalSince1970: $0) },
                        kind: info["rateLimitType"]?.stringValue,
                        utilization: Self.utilization(info)))
            ]
        default:
            if key.hasPrefix("result/") { return [.result(result(object, subtype: String(key.dropFirst(7))))] }
            return [AgentEvent.knownTypes.contains(key) ? .other(key) : .unknown(key)]
        }
    }

    func assistant(_ object: [String: JSONValue]) -> [AgentEvent] {
        let message = object["message"]?.objectValue ?? [:]
        let content = message["content"]?.arrayValue ?? []
        let usage = message["usage"]?.objectValue.map {
            AgentEvent.usage(message: message["id"]?.stringValue ?? "", Self.tokens($0))
        }
        return [usage].compactMap { $0 }
            + content.compactMap { block in
                guard let block = block.objectValue else { return nil }
                switch block["type"]?.stringValue {
                case "text": return .text(redactor.redact(block["text"]?.stringValue ?? ""))
                case "tool_use":
                    let name = block["name"]?.stringValue ?? ""
                    return .toolStart(
                        id: block["id"]?.stringValue ?? "", name: name,
                        summary: summary(tool: name, input: block["input"]?.objectValue ?? [:]))
                default: return nil
                }
            }
    }

    func toolResults(_ object: [String: JSONValue]) -> [AgentEvent] {
        let content = object["message"]?.objectValue?["content"]?.arrayValue ?? []
        return content.compactMap { block in
            guard let block = block.objectValue, block["type"]?.stringValue == "tool_result" else { return nil }
            let text: String =
                switch block["content"] {
                case .string(let value)?: value
                case .array(let parts)?:
                    parts.compactMap { $0.objectValue?["text"]?.stringValue }.joined(separator: "\n")
                default: ""
                }
            return .toolResult(
                id: block["tool_use_id"]?.stringValue ?? "", isError: block["is_error"]?.boolValue ?? false,
                summary: redact(text))
        }
    }

    func result(_ object: [String: JSONValue], subtype: String) -> RunResult {
        let usage = object["usage"]?.objectValue ?? [:]
        return RunResult(
            subtype: subtype, isError: object["is_error"]?.boolValue ?? (subtype != "success"),
            text: object["result"]?.stringValue.map(redactor.redact),
            usage: Self.tokens(usage),
            numTurns: object["num_turns"]?.intValue ?? 0, sessionID: object["session_id"]?.stringValue)
    }

    static func tokens(_ usage: [String: JSONValue]) -> TokenUsage {
        TokenUsage(
            input: usage["input_tokens"]?.intValue ?? 0, output: usage["output_tokens"]?.intValue ?? 0,
            cacheWrite: usage["cache_creation_input_tokens"]?.intValue ?? 0,
            cacheRead: usage["cache_read_input_tokens"]?.intValue ?? 0)
    }

    /// The bubble text for a tool call: the command, the file, or the query, redacted and shortened.
    func summary(tool: String, input: [String: JSONValue]) -> String {
        let keys = ["command", "file_path", "path", "pattern", "query", "url", "skill"]
        let detail = keys.lazy.compactMap { input[$0]?.stringValue }.first ?? ""
        return redact(detail.isEmpty ? tool : detail)
    }

    func redact(_ text: String) -> String {
        let clean = redactor.redact(text)
        guard clean.count > Self.summaryLimit else { return clean }
        return String(clean.prefix(Self.summaryLimit - 1)) + "…"
    }
}

extension StreamParser {
    static func utilization(_ info: [String: JSONValue]) -> Double? {
        let windows = info["unifiedWindows"]?.objectValue?.values.compactMap { window in
            window.objectValue?["utilization"]?.doubleValue
        }
        return windows?.max() ?? info["utilization"]?.doubleValue
    }
}

extension AgentEvent {
    /// The same event without what a tool or the model said, for a run that may read a private file.
    public var withoutWords: AgentEvent {
        switch self {
        case .text: .text("(not kept: this task may read a private file)")
        case .toolResult(let id, let isError, _): .toolResult(id: id, isError: isError, summary: "(not kept)")
        default: self
        }
    }
}

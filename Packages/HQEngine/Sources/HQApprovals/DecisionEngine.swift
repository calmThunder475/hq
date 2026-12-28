import CryptoKit
import Foundation
import GRDB
import HQModel
import HQStore

/// One tool call to decide: the CLI session asking, the tool and its input.
public struct ToolCall: Sendable, Equatable {
    public var session: String
    public var tool: String
    public var input: JSONValue

    public init(session: String, tool: String, input: JSONValue) {
        self.session = session
        self.tool = tool
        self.input = input
    }

    /// SHA-256 of the input's canonical JSON: what a single-use grant matches.
    public var inputHash: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = (try? encoder.encode(input)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public var command: String? { input.field("command")?.stringValue }
}

/// What the run looks like right now, read just before deciding (and again before a held call is allowed).
public struct GateState: Sendable, Equatable {
    public var handshake: Bool
    public var paused: Bool
    public var emergencyStop: Bool
    /// The goal has used more than the owner's budget for it.
    public var overBudget: Bool

    public init(handshake: Bool, paused: Bool = false, emergencyStop: Bool = false, overBudget: Bool = false) {
        self.handshake = handshake
        self.paused = paused
        self.emergencyStop = emergencyStop
        self.overBudget = overBudget
    }
}

/// The engine's answer. `rule` says which step decided (`grant:single#12`, `bash:deny:git-push`).
public enum Outcome: Sendable, Equatable {
    case allow(rule: String)
    case deny(Denial, rule: String)
    /// The owner decides in the Inbox. `pattern` is set when "Always for this employee" may be offered.
    case ask(rule: String, reason: String, inputHash: String, pattern: String?)

    public var rule: String {
        switch self {
        case .allow(let rule), .deny(_, let rule), .ask(let rule, _, _, _): rule
        }
    }
}

/// Owns every allow/deny decision (plan, M3 "One decision owner"). `evaluate` is a pure function over the call,
/// the run's scope, its state and the grants that could apply; `decide` reads those, evaluates, and commits a
/// grant's use with a compare-and-set, re-evaluating if another call used it first.
public actor DecisionEngine {
    let store: HQStore
    /// Calls seen since each unused single-use grant was made; after 5 the grant expires (resume contract).
    var callsSinceGrant: [Int64: Int] = [:]
    public static let unusedGrantCalls = 5

    public init(store: HQStore) { self.store = store }

    public func decide(_ call: ToolCall, scope: RunScope, state: GateState) throws -> Outcome {
        let now = store.now()
        for _ in 0..<3 {
            let grants = try candidateGrants(call, scope: scope, now: now)
            let outcome = Self.evaluate(call, scope: scope, state: state, grants: grants)
            guard case .allow(let rule) = outcome, rule.hasPrefix("grant:single#"),
                let id = Int64(rule.dropFirst("grant:single#".count))
            else {
                try countUnusedGrants(session: call.session, now: now)
                return outcome
            }
            if try consume(id, now: now) {
                callsSinceGrant[id] = nil
                try countUnusedGrants(session: call.session, now: now)
                return outcome
            }
            // Another call used it between the read and the write: decide again without it.
        }
        return .deny(.badRequest("the grant changed while deciding"), rule: "engine:retry-exhausted")
    }

    /// The decision order: run state, the role's tools, the tables (deny wins outright), a single-use grant, the
    /// tables' allow, a persistent grant, and otherwise the owner.
    public static func evaluate(_ call: ToolCall, scope: RunScope, state: GateState, grants: [GrantRecord])
        -> Outcome
    {
        if let refused = stateDenial(state) { return refused }
        guard scope.tools.contains(call.tool) else {
            return .deny(.notOnRoleList(call.tool), rule: "tool:not-on-role-list")
        }
        let verdict = leftOutRule(call, scope: scope, otherwise: rules(call, scope: scope))
        if case .deny(let rule, let denial) = verdict { return .deny(denial, rule: rule) }
        if scope.offline, case .ask(let rule, _) = verdict, ["bash:ask:network", "bash:ask:install"].contains(rule) {
            return .deny(
                .outright("Using the network, for a role that works only on the files the owner gave it"),
                rule: "role:offline")
        }
        if scope.unattended, case .ask(_, let reason) = verdict {
            return .deny(.outright("In training, asking for this (\(reason))"), rule: "run:unattended")
        }
        let hash = call.inputHash
        if let grant = grants.first(where: { $0.kind == "single" && $0.match == hash }), let id = grant.id {
            return .allow(rule: "grant:single#\(id)")
        }
        switch verdict {
        case .allow(let rule): return .allow(rule: rule)
        case .deny(let rule, let denial): return .deny(denial, rule: rule)
        case .ask(let rule, let reason):
            let pattern = ["bash:ask:path-outside", LeftOutFiles.rule].contains(rule) ? nil : persistentPattern(call)
            if let pattern, let grant = grants.first(where: { $0.kind == "persistent" && $0.match == pattern }),
                let id = grant.id
            {
                return .allow(rule: "grant:persistent#\(id)")
            }
            return .ask(rule: rule, reason: reason, inputHash: hash, pattern: pattern)
        }
    }

    static func stateDenial(_ state: GateState) -> Outcome? {
        if !state.handshake { return .deny(.noHandshake, rule: "state:no-handshake") }
        if state.emergencyStop { return .deny(.emergencyStop, rule: "state:emergency-stop") }
        if state.paused { return .deny(.paused, rule: "state:paused") }
        if state.overBudget { return .deny(.budget, rule: "state:budget") }
        return nil
    }

    /// The tables for one call, before grants.
    public static func rules(_ call: ToolCall, scope: RunScope) -> Verdict {
        switch call.tool {
        case "Bash":
            guard let command = call.command else {
                return .deny(rule: "tool:bad-input", denial: .badRequest("no command"))
            }
            return BashClassifier.classify(command, scope: scope)
        case "Read", "Write", "Edit", "MultiEdit", "NotebookEdit", "Glob", "Grep":
            return fileRule(call, scope: scope)
        case "WebSearch", "WebFetch":
            guard let sites = scope.sites else { return .allow(rule: "tool:web") }
            guard let text = call.input.field("url")?.stringValue, let url = URL(string: text), url.scheme == "https",
                let host = url.host()?.lowercased(), sites.contains(where: { host == $0 || host.hasSuffix("." + $0) })
            else { return .deny(rule: "tool:site", denial: .outright("Reading a site that isn't on your tools' list")) }
            return .allow(rule: "tool:site")
        case "Skill":
            // Only the phase's gstack skills HQ loaded for this run; never a skill from anywhere else.
            guard let name = call.input.objectValue?["skill"]?.stringValue, scope.skills.contains(name) else {
                return .deny(rule: "tool:skill", denial: .outright("That skill isn't one HQ loaded for this task"))
            }
            return .allow(rule: "tool:skill")
        default:
            return .allow(rule: "tool:on-role-list")
        }
    }

    static func fileRule(_ call: ToolCall, scope: RunScope) -> Verdict {
        let key =
            switch call.tool {
            case "NotebookEdit": "notebook_path"
            case "Glob", "Grep": "path"
            default: "file_path"
            }
        guard let text = call.input.field(key)?.stringValue else {
            if key == "path" { return .allow(rule: "path:worktree") }
            return .deny(rule: "tool:bad-input", denial: .badRequest("no \(key)"))
        }
        let path = scope.resolve(text, cwd: scope.worktree.path)
        let writes = ["Write", "Edit", "MultiEdit", "NotebookEdit"].contains(call.tool)
        if writes, scope.isClaudeSettings(path) {
            return .deny(rule: "path:deny:claude-settings", denial: .outright("Changing the owner's Claude settings"))
        }
        if scope.namesListener(path) {
            return .deny(rule: "path:deny:listener", denial: .outright("Touching HQ's listener"))
        }
        guard scope.allows(path, writes ? .write : .read) else {
            return .ask(rule: "bash:ask:path-outside", reason: "\(path) is outside the workspace")
        }
        return .allow(rule: "path:workspace")
    }

    /// A Bash call a persistent grant can match: exactly one simple command with plain words, no substitutions,
    /// env prefixes or redirections. Nil otherwise (compound commands always go to the Inbox).
    public static func persistentPattern(_ call: ToolCall) -> String? {
        guard call.tool == "Bash", let command = call.command,
            let script = try? ShellLexer.parse(command), script.unsupported.isEmpty,
            script.commands.count == 1, let only = script.commands.first,
            only.assignments.isEmpty, only.redirects.isEmpty, !only.background, !only.pipedFrom
        else { return nil }
        let words = only.words.compactMap(\.plain)
        guard words.count == only.words.count, !words.isEmpty else { return nil }
        return words.joined(separator: " ")
    }

    // MARK: Store

    func candidateGrants(_ call: ToolCall, scope: RunScope, now: Date) throws -> [GrantRecord] {
        try store.read { db in
            try GrantRecord.filter(
                Column("tool") == call.tool && Column("revoked_at") == nil
                    && ((Column("kind") == "single" && Column("session_id") == call.session && Column("used_at") == nil
                        && (Column("expires_at") == nil || Column("expires_at") > now))
                        || (Column("kind") == "persistent" && Column("employee_id") == scope.employee))
            ).fetchAll(db)
        }
    }

    /// Uses a single-use grant only if it is still unused: true when this call got it.
    func consume(_ id: Int64, now: Date) throws -> Bool {
        try store.write { db in
            try db.execute(
                sql: "UPDATE grants SET used_at = ? WHERE id = ? AND used_at IS NULL AND revoked_at IS NULL",
                arguments: [now, id])
            return db.changesCount == 1
        }
    }

    /// An Allow the resumed agent doesn't use within its first 5 tool calls expires (the Report notes it).
    func countUnusedGrants(session: String, now: Date) throws {
        let open = try store.read { db in
            try GrantRecord.filter(
                Column("kind") == "single" && Column("session_id") == session && Column("used_at") == nil
                    && Column("revoked_at") == nil && (Column("expires_at") == nil || Column("expires_at") > now)
            ).fetchAll(db)
        }
        for grant in open {
            guard let id = grant.id else { continue }
            let seen = (callsSinceGrant[id] ?? 0) + 1
            callsSinceGrant[id] = seen
            if seen >= Self.unusedGrantCalls {
                try store.write { db in
                    try db.execute(sql: "UPDATE grants SET expires_at = ? WHERE id = ?", arguments: [now, id])
                }
                callsSinceGrant[id] = nil
            }
        }
    }
}

extension JSONValue {
    func field(_ key: String) -> JSONValue? {
        if case .object(let fields) = self { return fields[key] }
        return nil
    }
}

import Darwin
import Foundation
import HQModel

/// Codex and Gemini (M7, owner change 19). A run is given to one only after the owner turned it on in HQ and its installed
/// version passed the self-test (`BrainDesk`), and its events must say that it is that brain's run (the handshake).
///
/// Neither CLI's hooks can hold a call for HQ the way Claude Code's do: Codex skips a hook that isn't trusted, lets the
/// tool run when one fails, and never asks one about web searches. So these adapters rely on the CLIs' own fences,
/// and give less than Claude Code gets: no network and no web for either, and no commands at all for Gemini.
public struct CLIFolders: Sendable {
    /// Where per-run policy files go (0700; each file 0600), and the CLIs' stderr.
    public var settings: URL
    public var logs: URL

    public init(settings: URL, logs: URL) {
        self.settings = settings
        self.logs = logs
    }
}

public struct CodexAdapter: AgentAdapter {
    public let executable: URL
    public let folders: CLIFolders
    /// Never HQ's whole environment: no API key can reach the CLI, so it can only use the owner's own sign-in.
    public let baseEnvironment: [String: String]
    public let redactor: Redactor
    public var watchdog: Duration = .seconds(30)
    public var stopGrace: Duration = .seconds(10)
    public var clock: any EngineClock = SystemClock()

    public init(executable: URL, folders: CLIFolders, baseEnvironment: [String: String], redactor: Redactor) {
        (self.executable, self.folders) = (executable, folders)
        (self.baseEnvironment, self.redactor) = (baseEnvironment, redactor)
    }

    /// `codex exec --json` with a permission profile of HQ's own. The owner's Codex settings and rules are left out, so
    /// nothing in them can widen it.
    public func arguments(for request: RunRequest) -> [String] {
        let limits = request.limits ?? RunLimits(tools: [])
        var arguments = [
            "exec", "--json", "--ignore-user-config", "--ignore-rules", "--skip-git-repo-check", "-C",
            request.workingDirectory.path,
        ]
        var settings = [
            ("approval_policy", Self.quoted("never")), ("default_permissions", Self.quoted("hq")),
            ("permissions.hq.filesystem", Self.files(limits)), ("permissions.hq.network.enabled", "false"),
            ("web_search", Self.quoted("disabled")), ("features.hooks", "false"), ("features.apps", "false"),
        ]
        // A run that only reads gets no command tool at all; HQ gives it what it reads.
        if Set(limits.tools).isDisjoint(with: ClaudeCodeAdapter.editTools + ["Bash"]) {
            settings.append(("features.shell_tool", "false"))
        }
        if let model = limits.model { settings.append(("model", Self.quoted(model))) }
        if let effort = limits.effort { settings.append(("model_reasoning_effort", Self.quoted(effort.rawValue))) }
        if let prompt = limits.systemPrompt { settings.append(("developer_instructions", Self.quoted(prompt))) }
        for (key, value) in settings { arguments += ["-c", "\(key)=\(value)"] }
        if let resume = request.resume { return arguments + ["resume", resume.sessionID, "--", resume.note] }
        return arguments + ["--", request.prompt]
    }

    /// The worktree, the run's own folders and what the system's tools need; everything else can't even be read.
    static func files(_ limits: RunLimits) -> String {
        let edits = !Set(limits.tools).isDisjoint(with: ClaudeCodeAdapter.editTools)
        let commands = limits.tools.contains("Bash")
        let worktree = limits.worktreeWritable && (edits || commands) ? "write" : "read"
        var rules = [(":minimal", quoted("read"))]
        rules.append((":workspace_roots", "{\(quoted("."))=\(quoted(worktree)),\(quoted(".git"))=\(quoted("read"))}"))
        rules += limits.readOnly.map { ($0.standardizedFileURL.path, quoted("read")) }
        rules += limits.writable.map { ($0.standardizedFileURL.path, quoted(edits || commands ? "write" : "read")) }
        return "{" + rules.map { "\(quoted($0.0))=\($0.1)" }.joined(separator: ",") + "}"
    }

    /// A TOML basic string.
    static func quoted(_ text: String) -> String {
        let escaped = text.unicodeScalars.map { scalar in
            switch scalar {
            case "\"": "\\\""
            case "\\": "\\\\"
            case "\n": "\\n"
            case "\t": "\\t"
            case _ where scalar.value < 32 || scalar.value == 127: String(format: "\\u%04X", scalar.value)
            default: String(scalar)
            }
        }
        return "\"" + escaped.joined() + "\""
    }

    public func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        CLILaunch(
            name: "codex", executable: executable, folders: folders,
            environment: baseEnvironment.merging(request.limits?.environment ?? [:]) { _, run in run },
            parser: CodexParser(redactor: redactor), watchdog: watchdog, stopGrace: stopGrace, clock: clock
        )
        .start(request) { _ in arguments(for: request) }
    }
}

public struct GeminiAdapter: AgentAdapter {
    public let executable: URL
    public let folders: CLIFolders
    /// Never HQ's whole environment: no API key can reach the CLI, so it can only use the owner's own sign-in.
    public let baseEnvironment: [String: String]
    public let redactor: Redactor
    public var watchdog: Duration = .seconds(30)
    public var stopGrace: Duration = .seconds(10)
    public var clock: any EngineClock = SystemClock()

    public init(executable: URL, folders: CLIFolders, baseEnvironment: [String: String], redactor: Redactor) {
        (self.executable, self.folders) = (executable, folders)
        (self.baseEnvironment, self.redactor) = (baseEnvironment, redactor)
    }

    /// `gemini -p` in its ordinary approval mode, where anything that would ask is refused. The folder isn't declared
    /// trusted, so settings and hooks inside a project never load.
    public func arguments(for request: RunRequest, sessionID: String, policy: URL) -> [String] {
        let limits = request.limits ?? RunLimits(tools: [])
        var arguments = [
            "--output-format", "stream-json", "--approval-mode", "default", "--extensions", "none", "--admin-policy",
            policy.path,
        ]
        for root in limits.writable { arguments += ["--include-directories", root.path] }
        if let model = limits.model { arguments += ["--model", model] }
        arguments += request.resume.map { ["--resume", $0.sessionID] } ?? ["--session-id", sessionID]
        // Gemini has no flag that adds to its instructions, so the role card leads the first message.
        let text =
            request.resume?.note
            ?? [limits.systemPrompt, request.prompt].compactMap(\.self).joined(separator: "\n\n")
        return arguments + ["--prompt=\(text)"]
    }

    /// Everything is refused but reading, and writing under the folders this run may change.
    public static func policy(for request: RunRequest) -> String {
        let limits = request.limits ?? RunLimits(tools: [])
        let tools = Set(limits.tools)
        var rules = [rule("\"*\"", "deny", 1)]
        var reading: [String] = []
        if tools.contains("Read") { reading += ["read_file", "read_many_files", "list_directory"] }
        if tools.contains("Glob") { reading.append("glob") }
        if tools.contains("Grep") { reading.append("grep_search") }
        if !reading.isEmpty { rules.append(rule(list(reading), "allow", 100)) }
        if !tools.isDisjoint(with: ClaudeCodeAdapter.editTools) {
            let writing = list(["write_file", "replace"])
            let roots = (limits.worktreeWritable ? [request.workingDirectory] : []) + limits.writable
            for root in roots {
                let path = escaped(root.standardizedFileURL.path)
                rules.append(rule(writing, "allow", 100, pattern: "\\x00\"file_path\":\"\(path)/"))
            }
            // A path that climbs out again is refused, whatever it starts with.
            rules.append(rule(writing, "deny", 900, pattern: "\"file_path\":\"[^\"]*\\.\\."))
        }
        return rules.joined(separator: "\n")
    }

    /// For RE2: a backslash before each character with a meaning, and before no other.
    private static func escaped(_ path: String) -> String {
        path.map { "\\.+*?()|[]{}^$".contains($0) ? "\\\($0)" : String($0) }.joined()
    }

    private static func list(_ names: [String]) -> String {
        "[" + names.map { "\"\($0)\"" }.joined(separator: ", ") + "]"
    }

    private static func rule(_ tools: String, _ decision: String, _ priority: Int, pattern: String? = nil) -> String {
        var lines = ["[[rule]]", "toolName = \(tools)"]
        if let pattern { lines.append("argsPattern = \(CodexAdapter.quoted(pattern))") }
        return (lines + ["decision = \"\(decision)\"", "priority = \(priority)", ""]).joined(separator: "\n")
    }

    public func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        let launch = CLILaunch(
            name: "gemini", executable: executable, folders: folders,
            environment: baseEnvironment.merging(request.limits?.environment ?? [:]) { _, run in run },
            parser: GeminiParser(redactor: redactor), watchdog: watchdog, stopGrace: stopGrace, clock: clock)
        return launch.start(request) { session in
            let policy = try launch.write(Self.policy(for: request), as: "\(session).toml")
            return arguments(for: request, sessionID: session, policy: policy)
        }
    }
}

/// Starts a CLI as its own process group and reads it line by line, as `ClaudeCodeAdapter` does without hooks.
struct CLILaunch {
    let name: String
    let executable: URL
    let folders: CLIFolders
    let environment: [String: String]
    let parser: any LineParser
    let watchdog: Duration
    let stopGrace: Duration
    let clock: any EngineClock

    func start(_ request: RunRequest, arguments: (String) throws -> [String]) -> AgentRun {
        let session = request.resume?.sessionID ?? request.sessionID ?? UUID().uuidString.lowercased()
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        do {
            try folder(folders.logs)
            let arguments = try arguments(session)
            var ends: [Int32] = [0, 0]
            guard pipe(&ends) == 0 else { throw ProcessGroupError.spawnFailed(errno) }
            defer { close(ends[1]) }
            let identity: ProcessIdentity
            do {
                identity = try ProcessGroup.spawn(
                    executable.path, arguments: arguments, directory: request.workingDirectory,
                    output: folders.logs.appending(path: "\(session).stderr"), environment: environment, pipe: ends[1])
            } catch {
                close(ends[0])
                throw error
            }
            StreamReader(
                descriptor: ends[0], identity: identity, parser: parser, continuation: continuation,
                watchdog: watchdog, clock: clock, raw: nil, onEnd: {}
            )
            .start()
            let (grace, clock) = (stopGrace, clock)
            return AgentRun(sessionID: session, events: events, process: identity) {
                Task.detached { await ProcessGroup.stop(identity, grace: grace, clock: clock) }
            }
        } catch {
            continuation.yield(.unknown("HQ couldn't start \(name): \(error)"))
            continuation.yield(.exited(status: 127))
            continuation.finish()
            return AgentRun(sessionID: session, events: events) {}
        }
    }

    private func folder(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    /// A new 0600 file in the settings folder, never in the worktree and never through a link.
    func write(_ text: String, as file: String) throws -> URL {
        try folder(folders.settings)
        let url = folders.settings.appending(path: file)
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
        }
        try FileHandle(fileDescriptor: descriptor, closeOnDealloc: true).write(contentsOf: Data(text.utf8))
        return url
    }
}

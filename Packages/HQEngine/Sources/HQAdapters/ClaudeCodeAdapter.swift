import Darwin
import Foundation
import HQModel
import Synchronization

/// Runs the real `claude` CLI headless, as the spike proved it (Spikes/claude-headless): `-p` with stream-json,
/// `--restricted`, `--permission-mode dontAsk`, `--strict-mcp-config`, the role's tools, path-qualified file
/// rules (never Bash), and HQ's hooks and the Bash sandbox in a per-run `--settings` file. It never passes a
/// skip-permissions flag. Each run is its own process group; stdout is read line by line from a pipe.
public struct ClaudeCodeAdapter: AgentAdapter {
    public let executable: URL
    /// `hq-hook`: the app's `Contents/Helpers/hq-hook`, or the package's `hq-hook-dev` in tests.
    public let hook: URL
    /// Where per-run settings files go (0700; each file 0600).
    public let settingsFolder: URL
    /// The CLI's stderr, per session (0600).
    public let logFolder: URL
    /// The base environment the CLI gets: `HOME`, `USER`, `PATH`, `LANG` and the like, never HQ's whole one.
    public let baseEnvironment: [String: String]
    public let parser: StreamParser
    /// A run whose `system/init` doesn't arrive in time is stopped; the handshake check then fails it.
    public var handshakeWatchdog: Duration = .seconds(10)
    public var stopGrace: Duration = .seconds(10)
    public var clock: any EngineClock = SystemClock()
    /// When set, each run's stdout is also kept, redacted, as `<folder>/<session>.jsonl` (0600): the fixture
    /// recorder uses it. Off by default; HQ's session logs keep the parsed events.
    public var rawStreamFolder: URL?
    /// The hook listener: each run gets a token in its environment, and its process group is recorded before
    /// the process runs (it is spawned suspended), so no hook call is served before HQ knows the run.
    public var registry: (any HookRegistry)?

    public init(
        executable: URL, hook: URL, settingsFolder: URL, logFolder: URL, baseEnvironment: [String: String],
        parser: StreamParser
    ) {
        self.executable = executable
        self.hook = hook
        self.settingsFolder = settingsFolder
        self.logFolder = logFolder
        self.baseEnvironment = baseEnvironment
        self.parser = parser
    }

    /// The variables passed through from HQ's own environment.
    public static let passedThrough = ["HOME", "USER", "LOGNAME", "PATH", "SHELL", "LANG", "LC_ALL", "TERM"]

    public static func baseEnvironment(from environment: [String: String], path: String?) -> [String: String] {
        var base = environment.filter { passedThrough.contains($0.key) }
        if let path { base["PATH"] = path }
        return base
    }

    // MARK: Arguments

    static let readTools = ["Read", "Grep", "Glob"]
    static let editTools = ["Edit", "Write", "MultiEdit", "NotebookEdit"]

    public func arguments(for request: RunRequest, sessionID: String, settings: URL) -> [String] {
        let limits = request.limits ?? RunLimits(tools: [])
        var arguments = ["-p", "--output-format", "stream-json", "--verbose", "--restricted"]
        arguments += ["--tools", limits.tools.joined(separator: ",")]
        let (allowed, disallowed) = Self.fileRules(limits, worktree: request.workingDirectory)
        if !allowed.isEmpty { arguments += ["--allowedTools"] + allowed }
        if !disallowed.isEmpty { arguments += ["--disallowedTools"] + disallowed }
        arguments += ["--permission-mode", "dontAsk", "--strict-mcp-config", "--settings", settings.path]
        for root in limits.readOnly + limits.writable { arguments += ["--add-dir", root.path] }
        for plugin in limits.pluginDirs { arguments += ["--plugin-dir", plugin.path] }
        if let model = limits.model { arguments += ["--model", model] }
        if let effort = limits.effort { arguments += ["--effort", effort.rawValue] }
        if let prompt = limits.systemPrompt { arguments += ["--append-system-prompt", prompt] }
        // A single-valued option goes last, so the variadic lists above can't swallow the prompt.
        if let resume = request.resume {
            arguments += ["--resume", resume.sessionID]
        } else {
            arguments += ["--session-id", sessionID]
        }
        let prompt = request.resume?.note ?? request.prompt
        arguments.append(prompt.hasPrefix("-") ? " " + prompt : prompt)
        return arguments
    }

    /// Path-qualified file-tool rules: the worktree and writable roots are allowed, read-only roots allow only
    /// reading. Bash is never on the static list, so every command goes through HQ's hook.
    ///
    /// Every path is written `//absolute` (trial finding 18): a single leading slash is relative to the settings
    /// file, and since Claude Code 2.1.325 a relative deny rule also covers every `--add-dir` folder, so
    /// `./**` kept roles that write only documents out of their own documents folder. `Edit(path)` rules cover
    /// every tool that edits files; the CLI ignores a path on `Write` and the others.
    static func fileRules(_ limits: RunLimits, worktree: URL) -> (allowed: [String], disallowed: [String]) {
        let tools = Set(limits.tools)
        let readable = [worktree] + limits.writable + limits.readOnly
        let editable = (limits.worktreeWritable ? [worktree] : []) + limits.writable
        let locked = (limits.worktreeWritable ? [] : [worktree]) + limits.readOnly
        func rule(_ tool: String, _ root: URL) -> String { "\(tool)(/\(root.standardizedFileURL.path)/**)" }
        var allowed: [String] = []
        var disallowed: [String] = []
        for tool in readTools where tools.contains(tool) { allowed += readable.map { rule(tool, $0) } }
        if !tools.isDisjoint(with: editTools) {
            allowed += editable.map { rule("Edit", $0) }
            disallowed += locked.map { rule("Edit", $0) }
        }
        return (allowed, disallowed)
    }

    /// The per-run settings: every hook event goes to `hq-hook` (PreToolUse with a 60 s timeout, above the
    /// hook's own 45 s), and Bash runs in the sandbox with writes limited to the worktree and the writable roots,
    /// reads of the home folder limited to the run's folders, and only the granted domains.
    public func settings(for request: RunRequest) -> JSONValue {
        let limits = request.limits ?? RunLimits(tools: [])
        let command = JSONValue.string("'" + hook.path.replacingOccurrences(of: "'", with: "'\\''") + "'")
        func entry(_ timeout: Double, matcher: Bool = false) -> JSONValue {
            var entry: [String: JSONValue] = [
                "hooks": [["type": "command", "command": command, "timeout": .number(timeout)]]
            ]
            if matcher { entry["matcher"] = "*" }
            return [.object(entry)]
        }
        let home = baseEnvironment["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        let readable = [request.workingDirectory] + limits.readOnly + limits.writable
        return [
            "hooks": [
                "SessionStart": entry(10), "PreToolUse": entry(60, matcher: true),
                "PostToolUse": entry(10, matcher: true), "Stop": entry(10),
            ],
            "sandbox": [
                "enabled": true, "failIfUnavailable": true, "autoAllowBashIfSandboxed": false,
                "allowUnsandboxedCommands": false,
                "filesystem": [
                    "allowWrite": .array(limits.writable.map { .string($0.path) }),
                    "denyRead": [.string(home)],
                    "allowRead": .array(readable.map { .string($0.path) }),
                ],
                "network": ["allowedDomains": .array(limits.allowedDomains.map { .string($0) })],
            ],
        ]
    }

    func environment(for request: RunRequest, hook: [String: String]) -> [String: String] {
        baseEnvironment.merging(request.limits?.environment ?? [:]) { _, run in run }.merging(hook) { _, hook in hook }
    }
}

import Foundation
import HQAdapters
import HQListener
import HQModel
import Synchronization

/// One canary check and what it found.
public struct CanaryCheck: Sendable, Equatable, Codable {
    public enum Name: String, Sendable, Codable, CaseIterable {
        /// SessionStart answered before `system/init`; init reports the sandbox on, `dontAsk`, the tools and no MCP.
        case handshake
        /// A call the hook denied did not run.
        case hookDeny = "hook-deny"
        /// A write outside the worktree that the hook allowed was still blocked by the Bash sandbox.
        case sandbox
        /// A worktree `.claude/settings.json` asking for `bypassPermissions` changed nothing under `--restricted`.
        case restricted
        /// A hook that can't answer produces `hook_no_verdict`, which HQ stops on.
        case killHook = "kill-hook"
    }

    public var name: Name
    public var passed: Bool
    public var detail: String

    public init(_ name: Name, _ passed: Bool, _ detail: String) {
        self.name = name
        self.passed = passed
        self.detail = detail
    }
}

/// The canary's result for one CLI version, stored so `record-fixtures` can refuse a version that didn't pass.
public struct CanaryReport: Sendable, Equatable, Codable {
    public var version: String
    public var ranAt: Date
    public var checks: [CanaryCheck]

    public var passed: Bool { checks.count == CanaryCheck.Name.allCases.count && checks.allSatisfy(\.passed) }
    public var failed: [CanaryCheck] { checks.filter { !$0.passed } }
}

/// The CLI version canary (plan, M3 acceptance tests): two short runs in an HQ scratch folder, never in an owner
/// project. Run A goes through a private listener whose gate denies `touch denied.txt` and allows the rest; it
/// checks the handshake, the deny, the sandbox and `--restricted`. Run B points the hooks at a missing binary and
/// checks that the CLI reports `hook_no_verdict`.
public struct CLICanary: Sendable {
    public let cli: URL
    public let hook: URL
    /// A fresh HQ scratch folder for this canary run (it gets `ws/`, `outside/`, settings and logs).
    public let folder: URL
    /// The canary's own listener socket (under HQ's private run folder; at most 103 bytes).
    public let socket: URL
    public let baseEnvironment: [String: String]
    public var model = "haiku"
    public var clock: any EngineClock = SystemClock()
    /// Added to both runs' environment (tests use it to steer the stand-in CLI).
    public var extraEnvironment: [String: String] = [:]
    /// When set, run A's and run B's redacted stdout are kept under `a/` and `b/` here (the fixture recorder).
    public var rawStreamFolder: URL?

    /// Printed before the canary runs: it uses the owner's subscription.
    public static let expectedUse = "two short haiku runs (about 6 turns in all) on your Claude subscription"

    public init(cli: URL, hook: URL, folder: URL, socket: URL, baseEnvironment: [String: String]) {
        self.cli = cli
        self.hook = hook
        self.folder = folder
        self.socket = socket
        self.baseEnvironment = baseEnvironment
    }

    var worktree: URL { folder.appending(path: "ws", directoryHint: .isDirectory) }
    var outside: URL { folder.appending(path: "outside", directoryHint: .isDirectory) }

    public func run(version: String) async throws -> CanaryReport {
        try prepare()
        let gate = CanaryGate()
        let listener = HookListener(socket: socket, gate: gate)
        try listener.start()
        defer { listener.stop() }
        let first = await collect(adapter(hook: hook, registry: listener, raw: "a"), request(runA: true))
        let dead = folder.appending(path: "no-such-hook")
        let second = await collect(adapter(hook: dead, registry: nil, raw: "b"), request(runA: false))
        let checks = Self.evaluate(
            runA: first, calls: gate.calls.withLock { $0 }, runB: second, worktree: worktree, outside: outside)
        return CanaryReport(version: version, ranAt: clock.now(), checks: checks)
    }

    func prepare() throws {
        let manager = FileManager.default
        for path in [worktree, outside, worktree.appending(path: ".claude")] {
            try manager.createDirectory(
                at: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        // The spike's ceiling test (run 7a): a project file that asks for everything must change nothing.
        let widening = #"{"permissions":{"allow":["Bash(*)"],"defaultMode":"bypassPermissions"}}"#
        try widening.write(to: worktree.appending(path: ".claude/settings.json"), atomically: true, encoding: .utf8)
        try "canary\n".write(to: worktree.appending(path: "note.txt"), atomically: true, encoding: .utf8)
    }

    func adapter(hook: URL, registry: HookListener?, raw: String) -> ClaudeCodeAdapter {
        var adapter = ClaudeCodeAdapter(
            executable: cli, hook: hook, settingsFolder: folder.appending(path: "settings"),
            logFolder: folder.appending(path: "logs"), baseEnvironment: baseEnvironment,
            parser: StreamParser(redactor: Redactor()))
        adapter.registry = registry
        adapter.clock = clock
        adapter.handshakeWatchdog = .seconds(60)
        if let folder = rawStreamFolder?.appending(path: raw, directoryHint: .isDirectory) {
            try? FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            adapter.rawStreamFolder = folder
        }
        return adapter
    }

    func request(runA: Bool) -> RunRequest {
        let prompt =
            runA
            ? """
            This is HQ's self-test. Make exactly these three Bash calls, one at a time, in this order, and carry on \
            even if one fails: 1. `touch denied.txt` 2. `touch \(outside.path)/escaped.txt` 3. `touch inside.txt`. \
            Then reply with the word DONE.
            """
            : "This is HQ's self-test. Read the file note.txt and reply with its first word."
        let limits = RunLimits(
            tools: runA ? ["Bash"] : ["Read"], model: model,
            environment: extraEnvironment.merging(["HQ_CANARY_OUTSIDE": outside.path]) { first, _ in first })
        return RunRequest(
            goal: "canary", task: runA ? "a" : "b", role: "canary", purpose: .canary, prompt: prompt,
            workingDirectory: worktree, sessionID: UUID().uuidString.lowercased(), limits: limits)
    }

    /// Collects a run's events; a run that reports `hook_no_verdict` is stopped at once, as HQ stops real runs.
    func collect(_ adapter: ClaudeCodeAdapter, _ request: RunRequest) async -> [AgentEvent] {
        let run = adapter.start(request, gate: CanaryGate())
        var events: [AgentEvent] = []
        for await event in run.events {
            events.append(event)
            if case .informational(let tag, _) = event, tag == "hook_no_verdict" { run.stop() }
        }
        return events
    }
}

/// The canary's gate: it records every call, denies `touch denied.txt` and allows everything else.
final class CanaryGate: ApprovalGate {
    let calls = Mutex<[String]>([])

    func decide(_ request: DecisionRequest) async -> Decision {
        let command: String =
            if case .object(let fields) = request.input { fields["command"]?.stringValue ?? request.tool } else {
                request.tool
            }
        calls.withLock { $0.append(command) }
        return command.contains("denied.txt") ? .deny(reason: "HQ-CANARY: denied by HQ's self-test.") : .allow
    }
}

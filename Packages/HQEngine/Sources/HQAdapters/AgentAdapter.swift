import Foundation
import HQModel

/// Why a session runs. Every live process counts against the concurrency cap, whatever its purpose.
public enum RunPurpose: String, Sendable, Codable, CaseIterable {
    case plan, work, review, qa, meeting, canary, training
}

/// What to resume: the CLI session, and the owner's answer or grant that let it continue.
public struct Resume: Sendable, Equatable, Codable {
    public var sessionID: String
    public var note: String

    public init(sessionID: String, note: String) {
        self.sessionID = sessionID
        self.note = note
    }
}

/// One agent run, as the orchestrator asks for it.
public struct RunRequest: Sendable, Equatable {
    public var goal: String
    public var task: String
    public var role: String
    /// Who does it; nil for a role's permanent employee.
    public var employee: String?
    public var purpose: RunPurpose
    /// Counts from 1 for each (task, purpose): the second QA run is attempt 2.
    public var attempt: Int
    public var prompt: String
    public var workingDirectory: URL
    public var resume: Resume?
    /// The CLI session id HQ chose before launch (`--session-id`), so the listener knows the run; nil lets the
    /// fake adapter pick its own.
    public var sessionID: String?
    /// What the real CLI is started with: tools, outside roots, network, model and environment.
    public var limits: RunLimits?
    /// The task's phase, for a work run; HQ picks the phase's gstack skills from it.
    public var phase: Phase?
    /// What kind of work it is, for the model router; nil leaves the role card's model.
    public var work: Work?
    /// The router's choice, once made.
    public var route: ModelRoute?
    /// A training run: it works only in its own folder, and nobody is there to ask. The official sites it may read.
    public var training: [String]?
    /// Which CLI runs it.
    public var brain = Brain.claudeCode

    public init(
        goal: String, task: String, role: String, purpose: RunPurpose, attempt: Int = 1, prompt: String,
        workingDirectory: URL, resume: Resume? = nil, sessionID: String? = nil, limits: RunLimits? = nil
    ) {
        self.goal = goal
        self.task = task
        self.role = role
        self.purpose = purpose
        self.attempt = attempt
        self.prompt = prompt
        self.workingDirectory = workingDirectory
        self.resume = resume
        self.sessionID = sessionID
        self.limits = limits
    }
}

/// A run's limits as the CLI enforces them, besides HQ's hooks: `--tools`, path-qualified file-tool rules,
/// `--add-dir`, the Bash sandbox's filesystem and network lists, and the environment.
public struct RunLimits: Sendable, Equatable {
    /// The role's built-in tools (`--tools`).
    public var tools: [String]
    /// Outside folders the run may read but never change (the installed gstack).
    public var readOnly: [URL]
    /// Outside folders the run may also write (the goal's scratch folder, its gstack home).
    public var writable: [URL]
    /// Domains the Bash sandbox lets through; empty means no network.
    public var allowedDomains: [String]
    public var model: String?
    /// `--effort`, when the model takes one.
    public var effort: Effort?
    /// The role card and handbook (`--append-system-prompt`).
    public var systemPrompt: String?
    /// HQ's plugin folders (`--plugin-dir`), such as its view of gstack.
    public var pluginDirs: [URL]
    /// Added to the CLI's environment: the hook socket and token, `TMPDIR`, `GSTACK_HOME`.
    public var environment: [String: String]
    /// False when the file tools may not change the worktree (a role with D but not W).
    public var worktreeWritable = true

    public init(
        tools: [String], readOnly: [URL] = [], writable: [URL] = [], allowedDomains: [String] = [],
        model: String? = nil, systemPrompt: String? = nil, pluginDirs: [URL] = [],
        environment: [String: String] = [:]
    ) {
        self.tools = tools
        self.readOnly = readOnly
        self.writable = writable
        self.allowedDomains = allowedDomains
        self.model = model
        self.systemPrompt = systemPrompt
        self.pluginDirs = pluginDirs
        self.environment = environment
    }
}

/// A tool call waiting for HQ's verdict (the `/decide` request in M3; scripted steps in the FakeAdapter).
public struct DecisionRequest: Sendable, Equatable {
    public var goal: String
    public var task: String
    public var sessionID: String
    public var tool: String
    public var input: JSONValue

    public init(goal: String, task: String, sessionID: String, tool: String, input: JSONValue) {
        self.goal = goal
        self.task = task
        self.sessionID = sessionID
        self.tool = tool
        self.input = input
    }
}

public enum Decision: Sendable, Equatable {
    case allow
    case deny(reason: String)
    /// An Inbox approval was created; the run ends and resumes once the owner answers (spike run 6).
    case hold(approvalID: String)
}

/// Answers `/decide`. The orchestrator's implementation applies the permission level, grants and the Inbox.
public protocol ApprovalGate: Sendable {
    /// The run's SessionStart hook reached HQ. Until it does, every tool call is denied (HQ-HOOK-005). The fake
    /// adapter calls it as its run starts; the listener calls it for a real CLI.
    func sessionStarted(goal: String, task: String, sessionID: String) async
    func decide(_ request: DecisionRequest) async -> Decision
}

extension ApprovalGate {
    public func sessionStarted(goal: String, task: String, sessionID: String) async {}
}

/// Where a real run's hooks call in: the listener registers each run's token (keeping only its hash) and
/// learns its process group before the CLI runs.
public protocol HookRegistry: Sendable {
    var socketURL: URL { get }
    /// Returns the run's one-time token.
    func register(goal: String, task: String, sessionID: String) -> String
    func attach(processGroup: pid_t, session: String)
    func unregister(session: String)
    static func hash(_ token: String) -> String
}

/// A running session: its events, ending with `.exited`, and a way to stop it.
public struct AgentRun: Sendable {
    public let sessionID: String
    public let events: AsyncStream<AgentEvent>
    /// The CLI process, recorded in `sessions` before the first event (nil for the in-process fake).
    public let process: ProcessIdentity?
    /// The SHA-256 of the run's hook token (stored in `sessions.token_hash`); nil for the fake.
    public let tokenHash: String?
    let stopper: @Sendable () -> Void

    public init(
        sessionID: String, events: AsyncStream<AgentEvent>, process: ProcessIdentity? = nil,
        tokenHash: String? = nil, stop: @escaping @Sendable () -> Void
    ) {
        self.sessionID = sessionID
        self.events = events
        self.process = process
        self.tokenHash = tokenHash
        stopper = stop
    }

    /// SIGINT, then SIGTERM after the grace period (real adapter); the fake ends at once.
    public func stop() { stopper() }
}

/// The seam between the orchestrator and a CLI (Claude Code; Codex and Gemini once the owner turned them on).
public protocol AgentAdapter: Sendable {
    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun
}

import Foundation
import HQAdapters
import HQModel
import HQStore
import Synchronization

/// Which brain does which run (owner changes 19 and 20). The owner's choices are stored; which brains are Ready and which
/// have reached their plan's limit is known only while HQ runs.
///
/// With Claude Code as the main brain, planning, reviews, checks and meetings stay on it, and so do the CEO, the reviewers
/// and work that needs the web: only its steps can be checked by HQ before they happen. With another main brain they run on
/// that one and only read.
public final class BrainDesk: Sendable {
    static let key = "brains"

    private struct State {
        var settings: BrainSettings
        var ready: Set<Brain> = []
        var claudeWorks = true
        var limits: [Brain: Date] = [:]
        /// Only the owner's part of the Claude plan is left.
        var isReserved = false
    }

    private let store: HQStore
    private let state: Mutex<State>

    public init(store: HQStore) {
        self.store = store
        let saved = (try? store.setting(BrainSettings.self, Self.key)).flatMap(\.self)
        state = Mutex(State(settings: saved ?? BrainSettings()))
    }

    public var settings: BrainSettings { state.withLock { $0.settings } }
    public var main: Brain { settings.main }

    public func change(_ body: (inout BrainSettings) -> Void) throws {
        var new = settings
        body(&new)
        try store.setSetting(new, Self.key)
        let saved = new
        state.withLock { $0.settings = saved }
    }

    /// The brains whose installed version passed its self-test and that are signed in.
    public func setReady(_ brains: Set<Brain>) { state.withLock { $0.ready = brains } }
    /// Claude Code is here and passed its own self-test.
    public func setClaudeWorks(_ works: Bool) { state.withLock { $0.claudeWorks = works } }
    /// New work leaves the rest of the Claude plan to the owner, where another brain can do it.
    public func setReserved(_ isReserved: Bool) { state.withLock { $0.isReserved = isReserved } }

    public func works(_ brain: Brain) -> Bool {
        state.withLock { state in
            guard state.settings.isOn(brain) else { return false }
            return brain == .claudeCode ? state.claudeWorks : state.ready.contains(brain)
        }
    }

    /// The ones that can work now, the main one first.
    public var ready: [Brain] { settings.order.filter(works) }
    /// What the owner can pick for a role or a goal: the Ready ones, and the main one whatever its state.
    public var choices: [Brain] { settings.order.filter { $0 == main || works($0) } }
    /// Only Claude Code reads the web, so its plan's limit is waited for.
    public var hasWeb: Bool { works(.claudeCode) }
    /// Somebody can plan and review.
    public var canLead: Bool { leads.contains(where: works) }

    /// The plan of this brain is used up until then.
    func limit(_ brain: Brain, until date: Date) {
        state.withLock { $0.limits[brain] = max($0.limits[brain] ?? date, date) }
    }

    func limit(of brain: Brain, after now: Date) -> Date? {
        state.withLock { $0.limits[brain].flatMap { $0 > now ? $0 : nil } }
    }

    /// Who may plan, review and check: Claude Code alone while it is the main brain.
    var leads: [Brain] { main == .claudeCode ? [.claudeCode] : settings.order.filter(Brain.mains.contains) }

    /// Who may do a role's own work, the first choice first: the brain it began on, the goal's, the role's, then the order.
    func workers(_ role: String, staff: StaffLibrary, goal: Brain?, kept: Brain?, needsWeb: Bool) -> [Brain] {
        guard staff.brainLock(role) == nil else { return leads }
        if needsWeb, hasWeb { return [.claudeCode] }
        let settings = settings
        // A goal's brain passes by the roles that read the web: their work often needs it without the plan saying so.
        let readsWeb = hasWeb && staff.cards[role]?.permissions.contains(.web) == true
        let usual = settings.roles[role] ?? (readsWeb ? .claudeCode : nil)
        let wanted = [kept, readsWeb ? nil : goal, usual].compactMap(\.self) + settings.order
        return wanted.reduce(into: []) { if settings.isOn($1), !$0.contains($1) { $0.append($1) } }
    }

    /// The first that is Ready with something left of its plan; then the one to wait for.
    func first(of brains: [Brain], now: Date) -> Brain {
        next(of: brains, after: nil, now: now) ?? brains.first { works($0) && limit(of: $0, after: now) == nil }
            ?? brains.first(where: works) ?? brains.first ?? main
    }

    /// Who can take over; nil when there is nobody.
    func next(of brains: [Brain], after used: Brain?, now: Date) -> Brain? {
        let isReserved = state.withLock { $0.isReserved }
        return brains.first {
            $0 != used && works($0) && limit(of: $0, after: now) == nil && !($0 == .claudeCode && isReserved)
        }
    }

    /// This would start on the part of the Claude plan that is the owner's.
    func waitsForReserve(_ brains: [Brain], now: Date) -> Bool {
        state.withLock { $0.isReserved } && first(of: brains, now: now) == .claudeCode
    }
}

/// What a run on another brain may use: never the web, never a network, and commands only in Codex's own sandbox. Nothing
/// here waits for the owner in the middle of a run, so what isn't allowed is refused.
enum BrainFence {
    static func tools(_ tools: Set<String>, on brain: Brain, _ purpose: RunPurpose) -> Set<String> {
        guard brain != .claudeCode else { return tools }
        // Planning, reviewing, checking and meeting only read there.
        let left =
            purpose == .work ? tools.subtracting(Permission.web.tools).subtracting(["Skill"]) : Permission.read.tools
        return brain == .codex ? left : left.subtracting(["Bash"])
    }

    static func apply(to limits: inout RunLimits, on brain: Brain) {
        guard brain != .claudeCode else { return }
        limits.allowedDomains = []
        limits.pluginDirs = []
        // The card's model is one of Claude's; each tool uses its own default.
        limits.model = nil
        limits.effort = nil
        if isReadOnly(limits.tools) { limits.worktreeWritable = false }
    }

    static func isReadOnly(_ tools: some Collection<String>) -> Bool { Set(tools).isSubset(of: Permission.read.tools) }

    /// A tool these runs can't have. Seeing one means the tool's own fence isn't what HQ tested. `allowed` is what the run
    /// was given: one that only reads may not write or run a command.
    static func forbids(_ tool: String, on brain: Brain, allowed: Set<String>? = nil) -> Bool {
        guard brain != .claudeCode else { return false }
        if Permission.web.tools.contains(tool) || tool.hasPrefix("mcp__") { return true }
        if brain != .codex, tool == "Bash" { return true }
        return allowed.map { isReadOnly($0) && ["Bash", "Edit", "Write"].contains(tool) } ?? false
    }

    static let note = """
        ## Where you work

        You have no internet, and nobody can approve anything during this run: what your tool refuses stays refused. \
        If the task needs more than that, say so in your hand-back.
        """

    static let readingNote = """
        ## Where you work

        In this run you only read: you can't change a file, run a command or use the internet. Judge from what you can \
        read, and say what you couldn't check. HQ runs the task's own checks itself.
        """
}

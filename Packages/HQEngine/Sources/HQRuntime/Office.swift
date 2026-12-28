import Foundation
import GRDB
import HQAdapters
import HQCanary
import HQCompany
import HQGit
import HQListener
import HQModel
import HQOrchestrator
import HQStore
import Synchronization

/// Where the running office finds things: HQ's folders, the owner's home, the `hq-hook` helper and an optional
/// Settings override for `claude`.
public struct OfficeSetup: Sendable {
    public var paths: HQPaths
    public var home: URL
    public var environment: [String: String]
    /// The app's `Contents/Helpers/hq-hook` (or `hq-hook-dev` in tests).
    public var hook: URL
    public var claudeOverride: URL?
    /// A folder holding `Staff/roles/` and `Company/handbook.md` (the app's resources, or the repo in tests),
    /// copied to the data root on first launch. Nil: use what the data root already has.
    public var staffSource: URL?
    public var clock: any EngineClock = SystemClock()
    public var config = OrchestratorConfig()
    /// How HQ asks the owner's login shell for `claude`; tests replace it.
    public var loginShell: @Sendable () -> String? = { CLIDiscovery.loginShellLookup() }
    /// A live test answers some runs itself (the CEO's plan, so the plan's shape is fixed); every other run goes
    /// to the real CLI. Always nil in the app.
    public var answers: (@Sendable (RunRequest, any ApprovalGate) -> AgentRun?)?
    /// Runs `claude auth status --json`; tests replace it.
    public var authStatus: @Sendable (URL) -> String? = { Command.output($0.path, ["auth", "status", "--json"]) }

    /// Reads the CLI's model list (its start-up handshake: no prompt, no quota); tests replace it.
    public var modelList: @Sendable (URL) -> ModelCatalog? = { ModelProbe.read($0) }
    /// True: a new Claude Code version waits for the owner's yes before its self-test. The app passes its setting.
    public var asksBeforeSelfTest = true
    /// The tools' versions, for training; tests replace it.
    public var toolVersions: @Sendable () -> [String: String] = { ToolVersions.read() }
    /// Codex and Gemini: where HQ looks for them, and the login shell that installs them; tests use stand-ins.
    public var brains = BrainSetup()
    /// The weekly look for a newer gstack.
    public var gstack = GstackUpdates()
    /// The owner's days and nights.
    public var calendar = Calendar.autoupdatingCurrent
    /// `allLarge` only for the eval comparison's baseline.
    public var routing = RouterSettings.Mode.routed
    /// Where HQ's own folders go when a goal is over; tests use a folder of their own.
    public var trash: any Trash = SystemTrash()

    public init(
        paths: HQPaths, home: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment, hook: URL, claudeOverride: URL? = nil,
        staffSource: URL? = nil
    ) {
        self.staffSource = staffSource
        self.paths = paths
        self.home = home
        self.environment = environment
        self.hook = hook
        self.claudeOverride = claudeOverride
    }
}

/// The real adapter behind a lock, so the owner can point HQ at another `claude` (Settings) without a relaunch.
/// With no CLI found, a run ends at once as a crash; new starts are paused by the banner before that happens.
final class CurrentCLI: AgentAdapter {
    let adapter = Mutex<ClaudeCodeAdapter?>(nil)
    /// The other brains that are Ready.
    let others = Mutex<[Brain: any AgentAdapter]>([:])
    let answers: (@Sendable (RunRequest, any ApprovalGate) -> AgentRun?)?

    init(answers: (@Sendable (RunRequest, any ApprovalGate) -> AgentRun?)? = nil) { self.answers = answers }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        if let run = answers?(request, gate) { return run }
        let other = others.withLock { $0[request.brain] }
        let found: (any AgentAdapter)? = request.brain == .claudeCode ? adapter.withLock { $0 } : other
        if let found { return found.start(request, gate: gate) }
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        continuation.yield(.unknown("HQ-CANARY-001: HQ can't find \(request.brain.title)."))
        continuation.yield(.exited(status: 127))
        continuation.finish()
        return AgentRun(sessionID: request.sessionID ?? UUID().uuidString.lowercased(), events: events) {}
    }
}

/// The running office: one store, one owner gate shared by the hook listener and the orchestrators, the real
/// Claude Code adapter, and the demo's orchestrator on recorded employees. It keeps the readiness lines and the
/// banners current and pauses new starts while any banner says so (plan, M3).
public actor Office {
    nonisolated public let setup: OfficeSetup
    nonisolated public let store: HQStore
    nonisolated public let git: HQGit
    nonisolated public let gate: OwnerGate
    nonisolated public let listener: HookListener
    /// Real goals, on the `claude` CLI.
    nonisolated public let orchestrator: Orchestrator
    /// The demo goal, on the FakeAdapter: no CLI, no quota.
    nonisolated public let demo: Orchestrator
    /// Picks each run's model and effort (owner change 7); Settings → Models edits it.
    nonisolated public let router: ModelRouter
    /// Which brain does which run (owner change 19); Settings → Models → Brains and the Staff window edit it.
    nonisolated public let brains: BrainDesk
    var brainStates: [Brain: BrainLine] = [:]
    /// The installer, sign-in or self-test that runs for a brain now.
    var brainWork: [Brain: Task<Void, Never>] = [:]
    /// Versions HQ tested by itself this launch.
    var brainsTested: Set<String> = []
    public internal(set) var brainNotice: OwnerNotice?
    /// The `claude` whose model list was read this launch.
    var modelsReadFrom: String?
    let cli: CurrentCLI
    /// The role cards and handbook the real orchestrator uses; `problems` names any card left out.
    let library: Mutex<StaffLibrary>
    /// Who works here: one permanent employee per role, and the temporary copies.
    nonisolated public let company: Company
    nonisolated public let projects: Projects
    let opened: Date
    var workload: Task<Void, Never>?
    nonisolated public let book: TrainingBook
    var training: Task<Void, Never>?
    /// The night the owner stopped everyone in.
    var trainingHeld: Night?
    /// What became of the gstack upgrade the owner asked for.
    public internal(set) var gstackNotice: OwnerNotice?
    /// What HQ put right at launch in goals an older version left half done.
    public internal(set) var repairNotice: OwnerNotice?
    /// Old history that couldn't be moved to the Trash.
    public internal(set) var historyNotice: OwnerNotice?

    /// The first-launch lines, for the brains the owner uses.
    public var checks: [ReadinessCheck] { Readiness.fitted(claudeChecks, to: brains) }
    /// What HQ found, Claude Code's lines included.
    private(set) var claudeChecks: [ReadinessCheck] = []
    public private(set) var banners: [Banner] = []
    /// The banners of the last look at the CLI and the listener.
    private var found: [Banner] = []
    var reservePause: QuotaReserve.Pause?
    public private(set) var cliPath: URL?
    var listenerProblem: String?
    /// Settings → Brains → Claude Code path (or the banner's Find Claude Code); wins over every lookup.
    var claudeOverride: URL?
    public private(set) var canaryRunning = false
    var asksBeforeSelfTest: Bool
    /// The version HQ tested by itself this launch, and what the owner should know about it.
    var selfTested: String?
    public internal(set) var selfTestNotice: OwnerNotice?
    /// New work can't start; every unfinished goal moves on when it can.
    var startsWait = true
    /// The Claude plan is kept for the owner while other brains go on.
    var othersGoOn = false
    /// When HQ last looked whether the owner's projects changed.
    var projectsLookedAt = Date.distantPast
    var driving: Set<String> = []
    var again: Set<String> = []
    /// Callers of `settle`, resumed when their goal stops moving.
    var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    /// Where each goal stopped last time it was moved.
    public internal(set) var lastProgress: [String: GoalProgress] = [:]
    /// Why the last move of each goal threw, if it did.
    public internal(set) var lastError: [String: String] = [:]

    public init(_ setup: OfficeSetup) throws {
        self.setup = setup
        claudeOverride = setup.claudeOverride
        asksBeforeSelfTest = setup.asksBeforeSelfTest
        cli = CurrentCLI(answers: setup.answers)
        try setup.paths.createFolders()
        let redactor = Redactor()
        store = try HQStore.open(paths: setup.paths, clock: setup.clock, redactor: redactor)
        var git = HQGit(
            paths: setup.paths, redactor: redactor, policy: WorkspacePolicy(environment: setup.environment),
            trash: setup.trash)
        // The only folders of the owner's HQ may open are the ones they added in Projects.
        git.access = { [store] in try store.projectAccess($0) }
        self.git = git
        gate = OwnerGate(store: store, redactor: redactor)
        router = ModelRouter(store: store, mode: setup.routing)
        brains = BrainDesk(store: store)
        listener = HookListener(socket: setup.paths.hookSocket, gate: gate)
        var checks = SandboxedCommands(paths: setup.paths, home: setup.home)
        checks.clock = setup.clock
        // HQ's own checks run in its copy; they can't read the folder it came from.
        checks.ownersFolders = { [store] in ((try? store.projectFolders()) ?? []).map { URL(filePath: $0.path) } }
        let staff = try Self.installStaff(from: setup.staffSource, paths: setup.paths)
        library = Mutex(staff)
        var config = setup.config
        config.staff = staff
        config.router = router
        config.brains = brains
        config.asksAboutWeb = true
        company = Company(store: store)
        projects = Projects(store: store)
        book = TrainingBook(store: store)
        opened = setup.clock.now()
        try company.seed(staff.cards.values.map { (role: $0.role, name: $0.name) })
        // Every role always has its permanent employee, so the CEO plans with every role that has a valid card.
        if !staff.cards.isEmpty {
            config.hiredRoles = Set(staff.cards.keys)
            config.employees = try company.byRole()
        }
        // The installed gstack, seen through HQ's own plugin folder; without it every phase uses the fallback.
        let install = GstackInstall.scan(setup.home.appending(path: ".claude/skills/gstack"))
        config.gstack = install.flatMap { try? GstackPlugin.build($0, scratch: setup.paths.scratch) }
        orchestrator = Orchestrator(
            store: store, git: git, adapter: cli, clock: setup.clock, config: config, commands: checks, gate: gate)
        demo = Orchestrator(
            store: store, git: git, adapter: try DemoGoal.adapter(clock: setup.clock, git: git), clock: setup.clock,
            config: setup.config, gate: gate)
    }

    /// Copies each bundled card and the handbook into the data root unless the owner already has that file, then
    /// loads the data root's copies.
    static func installStaff(from source: URL?, paths: HQPaths) throws -> StaffLibrary {
        let roles = paths.dataRoot.appending(path: "Staff/roles", directoryHint: .isDirectory)
        let handbook = paths.dataRoot.appending(path: "Company/handbook.md")
        let files = FileManager.default
        try files.createDirectory(at: roles, withIntermediateDirectories: true)
        try files.createDirectory(at: handbook.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let source {
            let bundled = source.appending(path: "Staff/roles", directoryHint: .isDirectory)
            for card in (try? files.contentsOfDirectory(at: bundled, includingPropertiesForKeys: nil)) ?? []
            where card.pathExtension == "md" {
                let target = roles.appending(path: card.lastPathComponent)
                try installCard(card, at: target)
            }
            let bundledHandbook = source.appending(path: "Company/handbook.md")
            if files.fileExists(atPath: bundledHandbook.path) { try installCard(bundledHandbook, at: handbook) }
        }
        if let source { try installDrills(from: source, paths: paths) }
        return StaffLibrary.load(roles: roles, handbook: handbook)
    }

    /// Launch: the recovery table first (survivors from the last launch are stopped, Working tasks resume their
    /// session with a new token), then the listener, then the readiness check, which moves every unfinished goal on
    /// as soon as work can start. The demo needs no CLI, so it never waits for that.
    @discardableResult
    public func launch() async throws -> RecoveryReport {
        let report = try await orchestrator.recover()
        repairNotice = Self.notice(of: report.repaired)
        await orchestrator.slots.setPriorities(try projects.priorities())
        try book.failInterrupted()
        findProjects()
        watchWorkload()
        startListener()
        await refresh()
        if try store.goal(DemoGoal.id)?.isUnderWay == true { Task { await self.kick(DemoGoal.id) } }
        return report
    }

    func startListener() {
        do {
            try listener.start()
            listenerProblem = nil
        } catch {
            listenerProblem = String(describing: error)
        }
    }

    /// Restarts the listener on the same socket. Registered runs keep their tokens, so running sessions carry on.
    @discardableResult
    public func restartListener() async -> Bool {
        listener.stop()
        startListener()
        await refresh()
        return listenerProblem == nil
    }

    /// Finds `claude` again, reads its version, sign-in and stored canary, and updates the lines, the banners and
    /// whether new starts are paused.
    public func refresh() async {
        let override = claudeOverride ?? setup.environment["HQ_CLAUDE"].map { URL(filePath: $0) }
        let setup = setup
        // The lookups run processes (the login shell, `claude --version`); they never hold the actor.
        let (located, version, auth) = await Task.detached {
            let located = CLIDiscovery.locate(override: override, home: setup.home, loginShell: setup.loginShell)
            return (located, located.flatMap(CLIDiscovery.version(of:)), located.flatMap(setup.authStatus))
        }.value
        if located != cliPath { install(located) }
        if let located, modelsReadFrom != "\(located.path) \(version ?? "")" {
            modelsReadFrom = "\(located.path) \(version ?? "")"
            await readModels()
        }
        var inputs = ReadinessInputs(
            cli: located, version: version, authStatusJSON: auth,
            gstackVersion: ReadinessProbe.gstackVersion(home: setup.home), listenerProblem: listenerProblem,
            canary: CLIReadiness.assess(version: version, store: CanaryStore(paths: setup.paths)),
            freeGigabytes: ReadinessProbe.freeGigabytes(at: setup.paths.workRoot))
        inputs.testsItself = !asksBeforeSelfTest
        await apply(inputs)
        if brains.settings.isOn(.claudeCode) { testNewVersion(inputs) }
        lookAtBrains()
        await tidyHistory()
    }

    /// The pure half of `refresh`, for tests and for a state the app already knows.
    public func apply(_ inputs: ReadinessInputs) async {
        claudeChecks = Readiness.checks(inputs)
        found = Readiness.banners(inputs, at: setup.clock.now())
        brains.setClaudeWorks(!found.contains { $0.code.hasPrefix("HQ-CANARY") && !$0.informational })
        reservePause = currentReservePause()
        await settlePause()
    }

    /// Pauses new starts while any banner says so, and moves the waiting goals when none does any more.
    func settlePause() async {
        let now = setup.clock.now()
        // Others can go on: what is left of the Claude plan stays the owner's, and only what needs Claude Code waits.
        let isReserved = reservePause != nil && brains.ready.contains { $0 != .claudeCode }
        let wasReserved = othersGoOn
        othersGoOn = isReserved
        brains.setReserved(isReserved)
        let busy = brainStates[brains.main].map { $0.isBusy || $0.state == .off } ?? true
        let shown = Readiness.fitted(found, to: brains, busy: busy, at: now) + [reserveBanner].compactMap(\.self)
        banners = shown.sorted { !$0.informational && $1.informational }
        let reason = Readiness.pauseReason(banners)
        await orchestrator.pauseNewStarts(reason)
        let opened = reason == nil && (startsWait || isReserved != wasReserved)
        startsWait = reason != nil
        guard opened else { return }
        for goal in (try? unfinishedGoals()) ?? [] { Task { await self.kick(goal) } }
    }

    func install(_ executable: URL?) {
        cliPath = executable
        cli.adapter.withLock { current in
            guard let executable else { return current = nil }
            var adapter = ClaudeCodeAdapter(
                executable: executable, hook: setup.hook,
                settingsFolder: setup.paths.run.appending(path: "settings", directoryHint: .isDirectory),
                logFolder: setup.paths.logs,
                baseEnvironment: ClaudeCodeAdapter.baseEnvironment(from: setup.environment, path: nil),
                parser: StreamParser(redactor: store.redactor))
            adapter.registry = listener
            adapter.clock = setup.clock
            current = adapter
        }
    }

    /// Points HQ at another `claude` (nil goes back to the lookup) and checks again.
    public func useCLI(_ executable: URL?) async {
        claudeOverride = executable
        await refresh()
    }

    /// Runs the CLI canary on the current `claude` (two short haiku runs in HQ's scratch folder, never in a
    /// project), stores its result for this version and checks again. The caller has shown the owner
    /// `CLICanary.expectedUse` and had a yes: it uses subscription quota.
    @discardableResult
    public func runCanary() async throws -> CanaryReport? {
        guard !canaryRunning, let cli = cliPath, let version = CLIDiscovery.version(of: cli) else { return nil }
        canaryRunning = true
        defer { canaryRunning = false }
        let stamp = Int(setup.clock.now().timeIntervalSince1970)
        var canary = CLICanary(
            cli: cli, hook: setup.hook,
            folder: setup.paths.scratch.appending(path: "canary-\(stamp)", directoryHint: .isDirectory),
            socket: setup.paths.run.appending(path: "canary.sock"),
            baseEnvironment: ClaudeCodeAdapter.baseEnvironment(from: setup.environment, path: nil))
        canary.clock = setup.clock
        let report = try await canary.run(version: version)
        try CanaryStore(paths: setup.paths).save(report)
        if report.passed { selfTestNotice = nil }
        await refresh()
        return report
    }

    /// Why new starts are paused right now, if they are.
    public var pauseReason: String? { Readiness.pauseReason(banners) }

    // MARK: Owner controls

    /// The one approval entry point for the Inbox, the menu bar and notifications.
    /// The goal moves on by itself afterwards (`kick`).
    public func answer(approval id: String, _ answer: ApprovalAnswer, note: String? = nil) async throws {
        guard let goal = try store.read({ db in try ApprovalRecord.fetchOne(db, key: id)?.goalId }) else { return }
        try await owner(of: goal).answerApproval(id, answer: answer, note: note)
        Task { await self.kick(goal) }
    }

    public func shutDown() {
        for work in brainWork.values { work.cancel() }
        workload?.cancel()
        training?.cancel()
        listener.stop()
    }
}

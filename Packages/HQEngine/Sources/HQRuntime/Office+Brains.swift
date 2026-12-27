import Foundation
import HQAdapters
import HQCanary
import HQModel
import HQOrchestrator
import HQStore
import Synchronization

/// Where HQ looks for Codex and Gemini, and the shell that installs them.
public struct BrainSetup: Sendable {
    /// Nil: the usual folders, then the owner's login shell.
    public var folders: [URL]?
    /// Nil: the owner's own login shell.
    public var shell: URL?
    /// The local models' runner.
    public var runner = LocalRunner()

    public init() {}
}

/// One row of Settings → Models → Brains.
public struct BrainLine: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable {
        /// The owner hasn't turned it on, so HQ has only looked whether it is there.
        case off
        case notInstalled, installing, notSignedIn, signingIn, testing, ready
        case failed(String, fix: Fix)
    }

    /// The one thing to press about a failure.
    public enum Fix: Sendable, Equatable { case install, getNode, getHomebrew, getRunner, signOut, test }

    public let brain: Brain
    public var state: State
    public var version: String?
    public var path: String?
    /// What the installer said, while it runs and after it failed.
    public var said = ""
    /// How the last self-test went, in plain words.
    public var tested: [BrainReport.Line] = []
    /// The runner's own models that can use tools; the first is used unless the owner picks another.
    public var models: [String] = []

    public var id: Brain { brain }

    public init(_ brain: Brain, _ state: State) { (self.brain, self.state) = (brain, state) }

    public var isBusy: Bool { [.installing, .signingIn, .testing].contains(state) }

    public var words: String {
        switch state {
        case .off where brain == .local: "Off"
        case .off: path == nil ? "Off, not on this Mac" : "Off, installed"
        case .notInstalled: "Not installed"
        case .installing: "Installing…"
        case .notSignedIn: "Not signed in"
        case .signingIn: "Finish signing in, in your browser"
        case .testing: "Self-test…"
        case .ready: "Ready"
        case .failed(let why, _): "Failed: \(why)"
        }
    }
}

/// Choosing Codex or Gemini in HQ, installing them and signing in (owner change 19). Nothing of a brain is run before the
/// owner turned it on, and it can't be chosen before its version passed the self-test.
extension Office {
    /// In the owner's order, then the ones that are off.
    public func brainLines() -> [BrainLine] {
        let order = brains.settings.order
        return (order + Brain.allCases.filter { !order.contains($0) }).map { brain in
            brain == .claudeCode ? claudeLine : brainStates[brain] ?? BrainLine(brain, .off)
        }
    }

    /// Looks at every brain again: its program, version and sign-in, and the self-test of a version HQ doesn't know.
    func lookAtBrains() {
        for brain in Brain.others { look(at: brain) }
    }

    func look(at brain: Brain) {
        guard brainWork[brain] == nil else { return }
        guard brains.settings.isOn(brain) else {
            var line = BrainLine(brain, .off)
            line.path = CLIDiscovery.other(brain.command, in: brainFolders)?.path
            return show(line)
        }
        begin(brain) { await self.check(brain) }
    }

    // MARK: The owner's presses

    /// The owner read the sheet and pressed Turn on: their yes for this tool (gate 4).
    public func turnOn(_ brain: Brain) throws {
        guard !brains.settings.isOn(brain) else { return }
        try brains.change { $0.turn(brain, on: true) }
        try say("brain.on", brain)
        guard brain != .claudeCode else { return settleSoon() }
        look(at: brain)
    }

    /// Runs the command the owner just saw.
    public func install(_ install: BrainInstall) {
        let brain = install.brain
        guard brain != .local, brains.settings.isOn(brain), brainWork[brain] == nil else { return }
        show(BrainLine(brain, .installing))
        begin(brain) { await self.runInstall(install) }
    }

    public func signIn(_ brain: Brain) {
        guard brains.settings.isOn(brain), brainWork[brain] == nil, let tool = tool(brain) else { return }
        change(brain) { $0.state = .signingIn }
        begin(brain) {
            await tool.signIn()
            if brain == .claudeCode { return await self.claudeSignedIn() }
            await self.check(brain, afterSignIn: true)
        }
    }

    /// The owner gave up on the browser page, or an installer takes too long.
    public func cancelBrainWork(_ brain: Brain) async {
        guard let work = brainWork[brain] else { return }
        work.cancel()
        await work.value
        if brain == .claudeCode { brainStates[brain] = nil } else { look(at: brain) }
    }

    /// HQ's usual look at Claude Code says how it went; it runs once this step is over.
    private func claudeSignedIn() {
        brainStates[.claudeCode] = nil
        Task { await self.refresh() }
    }

    public func testBrain(_ brain: Brain) {
        guard brains.settings.isOn(brain), brainWork[brain] == nil else { return }
        begin(brain) { await self.check(brain, testsAgain: true) }
    }

    /// The program's own sign-out, then the brain is off. Its tasks go to the next one.
    public func signOut(_ brain: Brain) async throws {
        guard brain != .claudeCode else { return }
        if let work = brainWork[brain] {
            work.cancel()
            await work.value
        }
        let tool = brains.settings.isOn(brain) ? tool(brain) : nil
        try brains.change { $0.turn(brain, on: false) }
        cli.others.withLock { $0[brain] = nil }
        if let tool { await Task.detached { tool.signOut() }.value }
        try say("brain.off", brain)
        var line = BrainLine(brain, .off)
        line.path = tool?.executable.path
        show(line)
    }

    public func setBrain(_ brain: Brain, for role: String) throws {
        guard brain == brains.main || (staff.brainLock(role) == nil && brains.choices.contains(brain)) else { return }
        try brains.change { $0.roles[role] = brain == $0.main ? nil : brain }
    }

    public func dismissBrainNotice() { brainNotice = nil }

    // MARK: One brain, step by step

    /// One thing at a time per brain; a step that was cancelled leaves nothing behind it.
    private func begin(_ brain: Brain, _ body: @escaping @Sendable () async -> Void) {
        brainWork[brain] = Task {
            await body()
            self.brainWork[brain] = nil
        }
    }

    private func check(_ brain: Brain, afterSignIn: Bool = false, testsAgain: Bool = false) async {
        if brain == .local { return await checkLocal(testsAgain: testsAgain) }
        guard let tool = await find(brain) else { return show(BrainLine(brain, .notInstalled)) }
        var line = BrainLine(brain, .notSignedIn)
        line.path = tool.executable.path
        let (version, signedIn) = await Task.detached { (tool.version, await tool.signedIn()) }.value
        guard !Task.isCancelled else { return change(brain) { $0.state = .notSignedIn } }
        line.version = version
        guard let version else {
            line.state = .failed("\(brain.title) doesn't start.", fix: .install)
            return show(line)
        }
        switch signedIn {
        case .none: return show(line)
        case .paidKey:
            line.state = .failed(
                "it is signed in with an API key, which costs money for every run. Sign out, then sign in with "
                    + "\(brain.account).", fix: .signOut)
            return show(line)
        case .yes: break
        }
        if afterSignIn { try? say("brain.signed-in", brain) }
        await prove(line, version, try? adapter(tool), testsAgain: testsAgain, isWanted: afterSignIn)
    }

    /// The stored self-test of this version, or a new one: by itself once per version and launch; after that the owner
    /// starts it.
    func prove(
        _ start: BrainLine, _ version: String, _ adapter: (any AgentAdapter)?, testsAgain: Bool, isWanted: Bool = false
    ) async {
        let store = CanaryStore(paths: setup.paths), brain = start.brain
        guard let adapter else { return }
        if !testsAgain, let report = store.load(brain, version: version) { return show(start, report, adapter) }
        guard testsAgain || isWanted || brainsTested.insert("\(brain.rawValue) \(version)").inserted else {
            if case .failed(_, .test)? = brainStates[brain]?.state { return }
            var line = start
            line.state = .failed("its self-test hasn't run yet.", fix: .test)
            return show(line)
        }
        brainsTested.insert("\(brain.rawValue) \(version)")
        await test(adapter, start, version, store)
    }

    private func test(_ adapter: any AgentAdapter, _ start: BrainLine, _ version: String, _ store: CanaryStore) async {
        var line = start
        let brain = start.brain
        line.state = .testing
        show(line)
        do {
            let folder = setup.paths.scratch.appending(
                path: "canary-\(brain.rawValue)-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
            var test = BrainTest(brain: brain, adapter: adapter, folder: folder)
            test.clock = setup.clock
            let report = try await test.run(version: version)
            guard !Task.isCancelled else { return change(brain) { $0.state = .notSignedIn } }
            try store.save(report)
            show(line, report, adapter)
            guard !report.passed else { return brainNotice = nil }
            tell(brain, version, "failed its self-test. \(report.problem)")
        } catch is CancellationError {
            change(brain) { $0.state = .notSignedIn }
        } catch {
            line.state = .failed("\(error)", fix: .test)
            show(line)
            tell(brain, version, "couldn't be tested. \(error)")
        }
    }

    private func tell(_ brain: Brain, _ version: String, _ what: String) {
        brainNotice = OwnerNotice(
            id: "brain-\(brain.rawValue)-\(version)",
            text: self.store.redactor.redact(
                "\(brain.title) \(version) \(what) Nobody works with it, and its tasks go to the next brain. See "
                    + "Settings → Models → Brains."))
    }

    private func runInstall(_ install: BrainInstall) async {
        let brain = install.brain, said = Mutex("")
        let watching = Task {
            while !Task.isCancelled {
                try? await self.setup.clock.sleep(for: .milliseconds(500))
                self.change(brain) { $0.said = said.withLock { $0 } }
            }
        }
        let folder = brainFolder
        let outcome = try? await install.run(
            shell: shell,
            environment: BrainTool.environment(from: setup.environment, executable: shell, home: setup.home),
            folder: folder, clock: setup.clock
        ) { [redactor = store.redactor] text in said.withLock { $0 = redactor.redact(String(text.suffix(4_000))) } }
        watching.cancel()
        var line = BrainLine(brain, .notInstalled)
        line.said = said.withLock { $0 }
        switch outcome {
        case .done:
            try? say("brain.installed", brain, ["command": .string(install.command)])
            if brain == .claudeCode { return claudeSignedIn() }
            return await check(brain)
        case .missing(.npm):
            line.state = .failed("npm isn't on this Mac. It comes with Node.", fix: .getNode)
        case .missing(.homebrew): line.state = .failed("Homebrew isn't on this Mac.", fix: .getHomebrew)
        case .failed(let status):
            line.state = .failed("the installer stopped with an error (\(status)).", fix: .install)
        case .stopped, nil: break
        }
        show(line)
    }

    // MARK: Finding and starting it

    private var brainFolders: [URL] { setup.brains.folders ?? CLIDiscovery.usualFolders(home: setup.home) }

    /// An empty folder to start the programs in, so they find nothing of a project's.
    private var brainFolder: URL {
        let folder = setup.paths.scratch.appending(path: "brains", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }

    private var shell: URL {
        setup.brains.shell
            ?? setup.environment["SHELL"].flatMap { $0.hasPrefix("/") ? URL(filePath: $0) : nil }
            ?? URL(filePath: "/bin/zsh")
    }

    private func find(_ brain: Brain) async -> BrainTool? {
        if let found = tool(brain) { return found }
        guard setup.brains.folders == nil else { return nil }
        // Node version managers put programs where only the login shell knows.
        let shell = shell.path
        let line = await Task.detached {
            Command.run(shell, ["-lc", "command -v \(brain.command)"], timeout: 5)
        }.value?.split(separator: "\n").last.map(String.init)
        guard let line, line.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: line) else { return nil }
        return make(brain, URL(filePath: line))
    }

    private func tool(_ brain: Brain) -> BrainTool? {
        if let known = brainStates[brain]?.path, FileManager.default.isExecutableFile(atPath: known) {
            return make(brain, URL(filePath: known))
        }
        if brain == .claudeCode { return cliPath.map { make(brain, $0) } }
        return CLIDiscovery.other(brain.command, in: brainFolders).map { make(brain, $0) }
    }

    private func make(_ brain: Brain, _ executable: URL) -> BrainTool {
        var environment = BrainTool.environment(from: setup.environment, executable: executable, home: setup.home)
        if brain == .gemini, let held = try? GeminiAccount.hold(in: setup.paths.run.appending(path: "settings")) {
            environment.merge(held) { $1 }
        }
        var tool = BrainTool(brain: brain, executable: executable, environment: environment, folder: brainFolder)
        tool.clock = setup.clock
        return tool
    }

    private func adapter(_ tool: BrainTool) throws -> any AgentAdapter {
        let folders = CLIFolders(settings: setup.paths.run.appending(path: "settings"), logs: setup.paths.logs)
        switch tool.brain {
        case .gemini:
            var adapter = GeminiAdapter(
                executable: tool.executable, folders: folders, baseEnvironment: tool.environment,
                redactor: store.redactor)
            adapter.clock = setup.clock
            return adapter
        case .codex, .claudeCode, .local:
            var adapter = CodexAdapter(
                executable: tool.executable, folders: folders, baseEnvironment: tool.environment,
                redactor: store.redactor)
            adapter.clock = setup.clock
            return adapter
        }
    }

    // MARK: What is shown

    private func show(_ start: BrainLine, _ report: BrainReport, _ adapter: any AgentAdapter) {
        var line = start
        line.tested = report.lines
        line.state = report.passed ? .ready : .failed(report.problem, fix: .test)
        if report.passed { cli.others.withLock { $0[start.brain] = adapter } }
        show(line)
    }

    func show(_ line: BrainLine) {
        brainStates[line.brain] = line
        brains.setReady(Set(brainStates.values.filter { $0.state == .ready }.map(\.brain)))
        settleSoon()
    }

    /// Whether new work can start may depend on what was just found.
    func settleSoon() { Task { await self.settlePause() } }

    private func change(_ brain: Brain, _ body: (inout BrainLine) -> Void) {
        var line = brainStates[brain] ?? BrainLine(brain, .notInstalled)
        body(&line)
        show(line)
    }

    private func say(_ kind: String, _ brain: Brain, _ more: [String: JSONValue] = [:]) throws {
        let payload: [String: JSONValue] = ["brain": .string(brain.title)]
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: kind,
                payload: JSONValue.object(payload.merging(more) { $1 }).encodedString))
    }
}

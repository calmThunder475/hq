import Darwin
import Foundation
import GRDB
import HQAdapters
import HQGit
import HQHookKit
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQRuntime

/// An office in a short temporary root (the socket path must stay under 104 bytes), with no login shell and,
/// unless `claude` is given, no CLI anywhere.
struct OfficeRig {
    let root: URL
    let office: Office

    init(
        claude: URL? = nil, environment: [String: String] = [:], staff: URL? = nil, models: ModelCatalog? = nil,
        asks: Bool = true, signedIn: Bool = true,
        answers: (@Sendable (HQPaths) throws -> @Sendable (RunRequest, any ApprovalGate) -> AgentRun?)? = nil
    ) throws {
        try self.init(
            configure: { setup in
                setup.staffSource = staff
                setup.answers = try answers?(setup.paths)
                setup.asksBeforeSelfTest = asks
                setup.authStatus = { _ in #"{"loggedIn":\#(signedIn)}"# }
                setup.modelList = { _ in models }
            }, claude: claude, environment: environment)
    }

    init(
        configure: (inout OfficeSetup) throws -> Void, claude: URL? = nil, environment: [String: String] = [:]
    ) throws {
        root = URL(filePath: "/private/tmp/hq-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        let paths = HQPaths(dataRoot: root.appending(path: "d"), workRoot: root.appending(path: "w"))
        var setup = OfficeSetup(
            paths: paths, home: root.appending(path: "home"),
            environment: environment.merging(["PATH": "/usr/bin:/bin"]) { $1 },
            hook: URL(filePath: "/usr/bin/false"), claudeOverride: claude)
        setup.loginShell = { nil }
        setup.trash = TestTrash(folder: root.appending(path: "trash"))
        setup.authStatus = { _ in #"{"loggedIn":true}"# }
        setup.modelList = { _ in nil }
        setup.asksBeforeSelfTest = true
        setup.toolVersions = { [:] }
        setup.gstack.latest = { nil }
        setup.gstack.upgrade = { _ in "not in tests" }
        try configure(&setup)
        office = try Office(setup)
    }

    func tearDown() async {
        await office.shutDown()
        try? FileManager.default.removeItem(at: root)
    }

    /// A stand-in `claude` that only answers `--version`.
    static func standIn(in folder: URL, version: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = folder.appending(path: "claude")
        try "#!/bin/sh\necho '\(version) (Claude Code)'\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }
}

@Suite("The running office", .serialized)
struct OfficeTests {
    @Test func withNoCLIRealGoalsWaitButTheDemoRuns() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        #expect(await rig.office.banners.map { $0.code } == ["HQ-CANARY-001"])
        #expect(await rig.office.checks.first { $0.kind == .listener }?.passed == true)

        let orchestrator = rig.office.orchestrator
        try await orchestrator.createGoal(
            id: "g1", title: "Real work", prompt: "Write a file.", kind: .none)
        let paused = try await orchestrator.advance("g1")
        #expect({ if case .startsPaused(let reason) = paused { reason.hasPrefix("HQ-CANARY-001") } else { false } }())

        let demo = try await rig.office.demo.startDemo()
        #expect({ if case .startsPaused = demo { false } else { true } }(), "the demo needs no CLI: \(demo)")
        let held = try #require(
            try rig.office.store.read { db in
                try ApprovalRecord.filter(Column("goal_id") == DemoGoal.id).fetchOne(db)
            })
        try await rig.office.answer(approval: held.id, .allowOnce)
        let answered = try rig.office.store.read { db in try ApprovalRecord.fetchOne(db, key: held.id) }
        #expect(answered?.state == .allowed)
    }

    @Test func aRecordedCLIClearsTheBannersAndAnUnknownOneWaitsForTheCanary() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let recorded = try OfficeRig.standIn(in: bin.appending(path: "a"), version: "2.1.353")
        let rig = try OfficeRig(claude: recorded)
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        #expect(await rig.office.banners.isEmpty)
        #expect(await rig.office.pauseReason == nil)
        #expect(await rig.office.cliPath == recorded)
        let claudeLine = await rig.office.checks.first { $0.kind == .claude }
        #expect(claudeLine?.detail.hasPrefix("2.1.353 at ") == true)

        let unknown = try OfficeRig.standIn(in: bin.appending(path: "b"), version: "9.9.9")
        let other = try OfficeRig(claude: unknown)
        defer { Task { await other.tearDown() } }
        try await other.office.launch()
        #expect(await other.office.banners.map { $0.code } == ["HQ-CANARY-006"])
    }

    @Test func aListenerRestartKeepsThreeLiveSessionsWorking() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        let listener = rig.office.listener
        let tokens = (1...3).map { index in
            let token = listener.register(goal: "g1", task: "t\(index)", sessionID: "s\(index)")
            listener.attach(processGroup: getpgrp(), session: "s\(index)")
            return token
        }
        func handshake(_ index: Int) -> Int32 {
            let event = try! JSONSerialization.data(
                withJSONObject: ["hook_event_name": "SessionStart", "session_id": "s\(index)"])
            let environment = [
                HookWire.socketVariable: listener.socketURL.path, HookWire.tokenVariable: tokens[index - 1],
            ]
            return HookMain.respond(input: event, environment: environment).status
        }
        #expect((1...3).map(handshake) == [0, 0, 0])
        #expect(await rig.office.restartListener())
        #expect((1...3).map(handshake) == [0, 0, 0], "tokens survive a listener restart")
        #expect(await rig.office.banners.isEmpty == false, "no CLI, so the canary banner stays")
        #expect(await rig.office.banners.contains { $0.code == "HQ-LISTENER-001" } == false)
    }

    @Test func aListenerThatCannotBindShowsItsBannerAndPausesStarts() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        // Something that isn't a socket where the socket goes: the listener refuses to remove it.
        let socket = rig.office.setup.paths.hookSocket
        try FileManager.default.createDirectory(
            at: socket.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "not a socket".write(to: socket, atomically: true, encoding: .utf8)
        try await rig.office.launch()
        let banners = await rig.office.banners
        #expect(banners.first?.code == "HQ-LISTENER-001")
        #expect(await rig.office.pauseReason?.hasPrefix("HQ-LISTENER-001") == true)
        #expect(await rig.office.checks.first { $0.kind == .listener }?.passed == false)
        try FileManager.default.removeItem(at: socket)
        #expect(await rig.office.restartListener())
        #expect(await rig.office.banners.first?.code == "HQ-CANARY-001")
    }

    @Test func emergencyStopReachesTheDemoToo() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        _ = try await rig.office.demo.startDemo()
        try await rig.office.emergencyStop()
        let open = try rig.office.store.tasks(goal: DemoGoal.id).filter { !($0.taskState?.isFinished ?? true) }
        #expect(!open.isEmpty)
        #expect(open.allSatisfy { $0.taskState == .paused })
    }

    @Test func pauseEveryonePausesEveryOpenTaskAndKeepsGrants() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        _ = try await rig.office.demo.startDemo()
        let held = try #require(try rig.office.store.read { db in try ApprovalRecord.fetchOne(db) })
        try await rig.office.answer(approval: held.id, .allowOnce)
        try await rig.office.pauseEveryone()
        let open = try rig.office.store.tasks(goal: DemoGoal.id).filter { !($0.taskState?.isFinished ?? true) }
        #expect(open.allSatisfy { $0.taskState == .paused })
        let grants = try rig.office.store.read { db in try GrantRecord.fetchAll(db) }
        #expect(!grants.isEmpty)
        #expect(grants.allSatisfy { $0.revokedAt == nil })
    }

    @Test func theDemoWaitsInTheSnapshotAndAnAnswerCarriesItToItsReport() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        #expect(try await rig.office.snapshot().statusLine == "Office is quiet")
        try await rig.office.runDemo()
        let waiting = try await rig.office.snapshot()
        #expect(waiting.approvals.count == 1)
        #expect(waiting.statusLine.hasSuffix("1 waiting"))
        let held = try #require(waiting.approvals.first)
        #expect(held.goal == DemoGoal.id)
        #expect(!held.role.isEmpty)
        #expect(!held.summary.isEmpty)
        try await rig.office.answer(approval: held.id, .allowOnce)
        let deadline = Date().addingTimeInterval(30)
        var progress: GoalProgress?
        while Date() < deadline {
            progress = await rig.office.lastProgress[DemoGoal.id]
            if case .readyToMerge = progress { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect({ if case .readyToMerge = progress { true } else { false } }(), "\(String(describing: progress))")
        #expect(try await rig.office.snapshot().approvals.isEmpty)
    }

    @Test func statusLineReadsAsDesignWritesIt() {
        var snapshot = OfficeSnapshot()
        #expect(snapshot.statusLine == "Office is quiet")
        snapshot.working = 3
        #expect(snapshot.statusLine == "3 working")
        snapshot.approvals = [
            PendingApproval(
                id: "a", goal: "g", task: "t", role: "qa-engineer", tool: "Bash", summary: "npm install",
                pattern: nil, domains: [], createdAt: Date())
        ]
        snapshot.items = [OwnerItem(id: "a", kind: .heldCall, goal: "g", role: "qa-engineer", title: "npm install")]
        #expect(snapshot.statusLine == "3 working · 1 waiting")
        #expect(snapshot.approvals[0].headline == "QA engineer wants to run a command")
        snapshot.approvals[0].role = "backend-developer"
        snapshot.approvals[0].tool = "Write"
        #expect(snapshot.approvals[0].headline == "Backend developer wants to change a file")
    }

    @Test func diagnosticsAndCrashDetailsAreRedactedAndUseTilde() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        try await rig.office.runDemo()
        let session = try #require(try rig.office.store.read { db in try SessionRecord.fetchOne(db) })
        let details = try #require(try await rig.office.crashDetails(goal: session.goalId, task: session.taskId))
        #expect(!details.sessionID.isEmpty)
        #expect(details.logPath.hasSuffix(".jsonl"))
        #expect(!details.lastLines.isEmpty)
        #expect(details.lastLines.count <= Office.crashLineCount)

        // A secret that reached a log line comes out redacted in the bundle.
        let secret = "sk-ant-api03-" + String(repeating: "A", count: 40)
        let log = URL(filePath: try #require(session.logPath))
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"leak\":\"\(secret)\"}\n".utf8))
        try handle.close()
        let bundle = try await rig.office.diagnostics(appVersion: "0.1.0")
        #expect(bundle.contains("## Readiness"))
        #expect(bundle.contains("HQ-CANARY-001"))
        #expect(!bundle.contains(secret))
        #expect(!bundle.contains(rig.root.appending(path: "home").path))
    }

    @Test func nothingListensOnTheNetwork() async throws {
        let rig = try OfficeRig()
        defer { Task { await rig.tearDown() } }
        try await rig.office.launch()
        let lsof = Process()
        lsof.executableURL = URL(filePath: "/usr/sbin/lsof")
        lsof.arguments = ["-nP", "-a", "-p", String(getpid()), "-iTCP", "-sTCP:LISTEN"]
        let pipe = Pipe()
        lsof.standardOutput = pipe
        lsof.standardError = FileHandle.nullDevice
        try lsof.run()
        lsof.waitUntilExit()
        let output = String(bytes: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        #expect(output.isEmpty, "HQ opened a TCP listener: \(output)")
    }

    @Test func bundledCardsAreCopiedOnceAndTheOwnersEditsKept() async throws {
        let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let root = URL(filePath: "/private/tmp/hq-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = HQPaths(dataRoot: root.appending(path: "d"), workRoot: root.appending(path: "w"))
        let first = try Office.installStaff(from: repo, paths: paths)
        #expect(first.problems.isEmpty)
        #expect(first.cards.count == 32)
        #expect(first.handbook.hasPrefix("# HQ handbook"))
        let card = paths.dataRoot.appending(path: "Staff/roles/intern.md")
        let edited = try String(contentsOf: card, encoding: .utf8).replacingOccurrences(
            of: "model: haiku", with: "model: sonnet")
        try edited.write(to: card, atomically: true, encoding: .utf8)
        let second = try Office.installStaff(from: repo, paths: paths)
        #expect(second.cards["intern"]?.model == "sonnet", "the owner's edit survives a relaunch")
    }

    @Test func anEvalOrLiveTestOfficeRefusesTheOwnersFolders() async throws {
        let rig = try OfficeRig(environment: ["HQ_EVAL": "1"])
        let plain = try OfficeRig()
        #expect(rig.office.git.policy.evalMode)
        #expect(!plain.office.git.policy.evalMode)
        let outside = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Developer")
        #expect(throws: HQGitError.self) {
            try rig.office.git.prepare(goal: "g1", kind: .git, source: outside)
        }
        await rig.tearDown()
        await plain.tearDown()
    }

    @Test func goalNamesAreSafeSlugs() {
        #expect(Office.goalID("Write hello.txt!", suffix: "ab12cd") == "write-hello-txt-ab12cd")
        #expect(Office.goalID("Ünïcode ✨", suffix: "x1") == "n-code-x1")
        #expect(Office.goalID("!!!", suffix: "x1") == "goal-x1")
        let long = Office.goalID(String(repeating: "word ", count: 30), suffix: "ab12cd")
        #expect(long.count <= 48)
        #expect(long.range(of: "^[a-z0-9][a-z0-9-]{0,47}$", options: .regularExpression) != nil)
    }

    @Test func theTrialListShowsGoalsAndQuestionsButNotTheDemo() async throws {
        let rig = try OfficeRig()
        try await rig.office.launch()
        try await rig.office.orchestrator.createGoal(
            id: "g1", title: "Write hello", prompt: "x", kind: .none)
        try rig.office.store.write { db in
            try QuestionRecord(
                id: "q1", sessionId: "s", goalId: "g1", taskId: "t1", question: "SQLite or JSON?",
                optionsJson: #"[{"label":"A","detail":"SQLite"},{"label":"B"}]"#, recommended: "A", kind: "decision",
                createdAt: Date(timeIntervalSince1970: 0)
            ).insert(db)
        }
        _ = try await rig.office.runDemo()
        let goals = try await rig.office.goals()
        #expect(goals.map(\.id) == ["g1"])
        #expect(goals.first?.stateLine == "Queued")
        #expect(goals.first?.problem?.hasPrefix("Waiting: ") == true, "this office has no CLI, so starts wait")
        let questions = try await rig.office.questions()
        #expect(questions.first?.options == ["A: SQLite", "B"])
        #expect(questions.first?.kind == "decision")
        await rig.tearDown()
    }
}

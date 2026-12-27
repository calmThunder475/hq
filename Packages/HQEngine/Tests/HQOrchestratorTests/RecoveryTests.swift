import Darwin
import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// One launch of `hq-engine-testhost` on shared temporary roots.
struct Host {
    static let binary: String = {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return package.appending(path: ".build/debug/hq-engine-testhost").path
    }()

    let roots: URL
    let output: URL
    let process: ProcessIdentity

    static func launch(_ roots: URL, _ arguments: [String]) throws -> Host {
        let output = roots.appending(path: "host-\(UUID().uuidString).txt")
        let process = try ProcessGroup.spawn(
            binary,
            arguments: ["--data", roots.appending(path: "data").path, "--work", roots.appending(path: "HQ").path]
                + arguments, output: output)
        return Host(roots: roots, output: output, process: process)
    }

    var text: String { (try? String(contentsOf: output, encoding: .utf8)) ?? "" }

    /// Waits for a line starting with `prefix` and returns it.
    @discardableResult
    func wait(for prefix: String, seconds: Double = 60) async throws -> String {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let line = text.split(separator: "\n").first(where: { $0.hasPrefix(prefix) }) { return String(line) }
            try await Task.sleep(for: .milliseconds(30))
        }
        Issue.record("no \(prefix) from the host within \(seconds) s; output:\n\(text)")
        throw CancellationError()
    }

    /// SIGKILL, as a crash or a force quit would.
    func kill() {
        Darwin.kill(process.pid, SIGKILL)
        var status: Int32 = 0
        waitpid(process.pid, &status, 0)
    }

    /// Runs a launch to its end and returns its output.
    static func run(_ roots: URL, _ arguments: [String]) async throws -> String {
        let host = try launch(roots, arguments)
        try await host.wait(for: "PROGRESS")
        var status: Int32 = 0
        waitpid(host.process.pid, &status, 0)
        return host.text
    }
}

@Suite("Recovery after a kill, one test per stored state", .timeLimit(.minutes(3)))
struct RecoveryTests {
    let roots: URL

    init() throws {
        roots = FileManager.default.temporaryDirectory.appending(path: "hq-recover-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: roots, withIntermediateDirectories: true)
    }

    func store() throws -> HQStore {
        let paths = HQPaths(dataRoot: roots.appending(path: "data"), workRoot: roots.appending(path: "HQ"))
        return try HQStore.open(paths: paths, clock: ImmediateClock())
    }

    func killAt(_ arguments: [String], checkpoint: String) async throws -> String {
        let host = try Host.launch(roots, arguments)
        let line = try await host.wait(for: "CHECKPOINT \(checkpoint)")
        host.kill()
        return line
    }

    func resumedFlags(_ task: String, _ purpose: String) throws -> [Bool] {
        try store().read { db in
            try Bool.fetchAll(
                db, sql: "SELECT resumed FROM sessions WHERE task_id = ? AND purpose = ? ORDER BY rowid",
                arguments: [task, purpose])
        }
    }

    @Test func workingResumesAfterTheSurvivingProcessGroupIsStopped() async throws {
        let line = try await killAt(["--scenario", "happy", "--checkpoint", "work:t2"], checkpoint: "work")
        let fields = line.split(separator: " ")
        let pgid = try #require(Int32(fields[3]))
        #expect(ProcessGroup.groupExists(pgid), "the stand-in CLI and its grandchild outlive the host")
        let output = try await Host.run(roots, ["--scenario", "happy", "--recover"])
        #expect(output.contains("RECOVERED stopped=\(fields[2]) resuming=g1/t2"))
        #expect(output.contains("PROGRESS ready"))
        #expect(!ProcessGroup.groupExists(pgid), "the whole group is gone before the resume")
        #expect(try resumedFlags("t2", "work") == [false, true])
        let note = try store().read { db in
            try String.fetchOne(db, sql: "SELECT payload FROM events WHERE kind = 'engine.recovered'")
        }
        #expect(note?.contains("g1/t2") == true)
    }

    /// Definition of done 6, through the office the app opens (trial finding 14): force-quit HQ mid-goal, open it
    /// again, and the goal finishes with nobody touching it.
    @Test(arguments: ["plan:plan", "work:t2", "review:t2", "qa:t2"])
    func aForceQuitOfficeFinishesItsGoalAfterARelaunch(at checkpoint: String) async throws {
        let claude = roots.appending(path: "claude")
        try "#!/bin/sh\necho '2.1.353 (Claude Code)'\n".write(to: claude, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
        let short = URL(filePath: "/private/tmp/hq-rl-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: short, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: short) }
        let host = try Host.launch(short, ["--office", claude.path, "--checkpoint", checkpoint])
        try await host.wait(for: "CHECKPOINT")
        host.kill()
        let text = try await Host.run(short, ["--office", claude.path])
        #expect(text.contains("PROGRESS ready"), "\(text)")
    }

    @Test func inReviewResumesTheReviewRun() async throws {
        let line = try await killAt(["--scenario", "happy", "--checkpoint", "review:t2"], checkpoint: "review")
        #expect(try store().tasks(goal: "g1").first { $0.id == "t2" }?.taskState == .inReview)
        let output = try await Host.run(roots, ["--scenario", "happy", "--recover"])
        #expect(output.contains("PROGRESS ready"))
        #expect(!ProcessGroup.groupExists(try #require(Int32(line.split(separator: " ")[3]))))
        #expect(try resumedFlags("t2", "review") == [false, true])
    }

    @Test func asleepStaysAsleepAndWakesAtTheStoredReset() async throws {
        try await killAt(["--scenario", "rate-limit", "--checkpoint", "asleep"], checkpoint: "asleep")
        let asleep = try #require(try store().tasks(goal: "g1").first { $0.id == "t2" })
        #expect(asleep.taskState == .asleep)
        #expect(asleep.wakeAt == Date(timeIntervalSince1970: 1_800_018_000))
        let output = try await Host.run(roots, ["--scenario", "rate-limit", "--recover"])
        #expect(output.contains("resuming= ") || output.contains("resuming=\n"))
        #expect(output.contains("PROGRESS ready"))
        #expect(try resumedFlags("t2", "work") == [false, true])
    }

    @Test func anUnansweredApprovalStaysBlockedWithItsCard() async throws {
        try await killAt(["--scenario", "needs-approval", "--checkpoint", "after"], checkpoint: "after")
        let again = try await Host.run(roots, ["--scenario", "needs-approval", "--recover"])
        #expect(again.contains("t2=blocked(approval)"))
        #expect(try store().read { db in try ApprovalRecord.fetchAll(db) }.map(\.state) == [.pending])
        let answered = try await Host.run(roots, ["--scenario", "needs-approval", "--approval", "allow"])
        #expect(answered.contains("PROGRESS ready"))
    }

    @Test func anUnansweredQuestionStaysBlockedWithItsCard() async throws {
        try await killAt(["--scenario", "question", "--checkpoint", "after"], checkpoint: "after")
        let again = try await Host.run(roots, ["--scenario", "question", "--recover"])
        #expect(again.contains("t2=blocked(question)"))
        let answered = try await Host.run(roots, ["--scenario", "question", "--answer", "B"])
        #expect(answered.contains("PROGRESS ready"))
    }

    @Test func aBudgetPauseStaysUntilTheOwnerRaisesIt() async throws {
        try await killAt(["--scenario", "happy", "--budget", "3", "--checkpoint", "after"], checkpoint: "after")
        let again = try await Host.run(roots, ["--scenario", "happy", "--recover"])
        #expect(again.contains("PROGRESS budget"))
        #expect(again.contains("t2=blocked(budget)"))
        let raised = try await Host.run(roots, ["--scenario", "happy", "--raise-budget", "100"])
        #expect(raised.contains("PROGRESS ready"))
    }

    @Test func pausedStaysPausedAndResumesItsSessionWhenUnpaused() async throws {
        try await killAt(["--scenario", "happy", "--checkpoint", "work:t2"], checkpoint: "work")
        try await killAt(
            ["--scenario", "happy", "--recover", "--pause", "t2", "--checkpoint", "after"], checkpoint: "after")
        let again = try await Host.run(roots, ["--scenario", "happy", "--recover"])
        #expect(again.contains("t2=paused"))
        #expect(again.contains("t3=planned"))
        let resumed = try await Host.run(roots, ["--scenario", "happy", "--unpause", "t2"])
        #expect(resumed.contains("PROGRESS ready"))
        #expect(try resumedFlags("t2", "work") == [false, true])
    }

    @Test func hooksThatDidntLoadStayBlocked() async throws {
        var scenario = try Scenario.bundled("happy")
        scenario.runs.insert(
            Scenario.Script(
                match: .init(purpose: .work, task: "t1"),
                steps: Shapes.opening(OrchestratorConfig.workTools, mode: "acceptEdits") + [Shapes.result("Done.")]),
            at: 0)
        let file = roots.appending(path: "hooks.json")
        try JSONEncoder().encode(scenario).write(to: file)
        try await killAt(["--scenario-file", file.path, "--checkpoint", "after"], checkpoint: "after")
        let again = try await Host.run(roots, ["--scenario-file", file.path, "--recover"])
        #expect(again.contains("t1=blocked(hooks)"))
    }

    @Test func aGrantWrittenButNotUsedResumesAndKeepsItsExpiry() async throws {
        try await killAt(["--scenario", "needs-approval", "--checkpoint", "after"], checkpoint: "after")
        try await killAt(
            ["--scenario", "needs-approval", "--approval", "allow", "--no-advance"], checkpoint: "answered")
        let before = try #require(try store().read { db in try GrantRecord.fetchOne(db) })
        #expect(before.usedAt == nil)
        let output = try await Host.run(roots, ["--scenario", "needs-approval", "--recover"])
        #expect(output.contains("PROGRESS ready"))
        let after = try #require(try store().read { db in try GrantRecord.fetchOne(db) })
        #expect(after.usedAt != nil)
        #expect(after.expiresAt == before.expiresAt)
    }
}

@Suite("Process groups")
struct ProcessGroupTests {
    @Test func aStoredGroupThatIsNotThePIDsIsNeverSignalled() async throws {
        let own = getpid()
        let start = try #require(ProcessGroup.startTime(of: own))
        // Our own PID and start time, but our parent's group: stop must refuse rather than signal it.
        let foreign = ProcessIdentity(pid: own, pgid: getpgrp() == own ? 1 : getpgrp(), startTime: start)
        #expect(await ProcessGroup.stop(foreign, grace: .milliseconds(10), clock: SystemClock()) == false)
    }

    @Test func stoppingTheGroupStopsTheGrandchildToo() async throws {
        let group = try ProcessGroup.spawn("/bin/sh", arguments: ["-c", "sleep 60 & sleep 60"])
        defer { killpg(group.pgid, SIGKILL) }
        #expect(ProcessGroup.isAlive(group))
        try await Task.sleep(for: .milliseconds(100))
        #expect(ProcessGroup.groupExists(group.pgid))
        let stopped = await ProcessGroup.stop(group, grace: .seconds(2), clock: SystemClock())
        #expect(stopped)
        // The shell is our child: reap it so the zombie doesn't linger.
        var status: Int32 = 0
        waitpid(group.pid, &status, 0)
        #expect(!ProcessGroup.groupExists(group.pgid))
    }

    @Test func aReusedPIDIsNotMistakenForTheRun() throws {
        let group = try ProcessGroup.spawn("/bin/sleep", arguments: ["30"])
        defer {
            killpg(group.pgid, SIGKILL)
            var status: Int32 = 0
            waitpid(group.pid, &status, 0)
        }
        var other = group
        other.startTime -= 1
        #expect(ProcessGroup.isAlive(group))
        #expect(!ProcessGroup.isAlive(other))
    }
}

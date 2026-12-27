import Foundation
import HQModel
import Testing

@testable import HQOrchestrator

@Suite("Sandboxed done_when checks")
struct SandboxedCommandsTests {
    struct Rig {
        let paths: HQPaths
        let home: URL
        let worktree: URL
        var runner: SandboxedCommands

        init() throws {
            paths = try HQPaths.temporary(label: "hq-sandbox")
            try paths.createFolders()
            home = paths.workRoot.deletingLastPathComponent().appending(path: "home")
            worktree = paths.worktrees.appending(path: "g1-t1", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                at: home.appending(path: ".ssh"), withIntermediateDirectories: true)
            try "secret".write(to: home.appending(path: ".ssh/id_test"), atomically: true, encoding: .utf8)
            runner = SandboxedCommands(paths: paths, home: home)
        }
    }

    @Test func aCheckRunsInTheWorktreeAndReportsItsStatus() async throws {
        let rig = try Rig()
        let ok = try #require(await rig.runner.run("echo hello > made.txt && cat made.txt", in: rig.worktree))
        #expect(ok.status == 0, "\(ok.output)")
        #expect(ok.output.contains("hello"))
        #expect(FileManager.default.fileExists(atPath: rig.worktree.appending(path: "made.txt").path))
        let loud = await rig.runner.execute("yes line | head -n 200000; echo last", in: rig.worktree)
        #expect(loud.output.utf8.count <= SandboxedCommands.outputLimit)
        #expect(loud.output.hasSuffix("last\n"))
        let failed = try #require(await rig.runner.run("exit 3", in: rig.worktree))
        #expect(failed.status == 3)
    }

    @Test func theSandboxBlocksWritesOutsideReadsOfSecretsAndTheNetwork() async throws {
        let rig = try Rig()
        let outside = rig.home.appending(path: "escaped.txt")
        let write = await rig.runner.execute("echo x > '\(outside.path)'", in: rig.worktree)
        #expect(write.status != 0)
        #expect(!FileManager.default.fileExists(atPath: outside.path))
        let secret = await rig.runner.execute("cat '\(rig.home.path)/.ssh/id_test'", in: rig.worktree)
        #expect(secret.status != 0, "\(secret)")
        #expect(!secret.output.contains("secret"))
        let database = await rig.runner.execute("ls '\(rig.paths.dataRoot.path)'", in: rig.worktree)
        #expect(database.status != 0, "HQ's own data is unreadable")
        let network = await rig.runner.execute("/usr/bin/curl -s -m 5 https://example.com", in: rig.worktree)
        #expect(network.status != 0)
    }

    @Test func plannedCommandsGoThroughTheClassifierFirst() async throws {
        let rig = try Rig()
        #expect(rig.runner.refusal("git push origin main", in: rig.worktree)?.contains("refuses") == true)
        #expect(await rig.runner.run("git push origin main", in: rig.worktree) == nil)
        #expect(rig.runner.refusal("sudo ls", in: rig.worktree) != nil)
        #expect(rig.runner.refusal("ls -la", in: rig.worktree) == nil)
        let check = DoneWhenCheck(commands: rig.runner)
        let outcome = await check.check([.command("git push origin main"), .command("true")], in: rig.worktree)
        #expect(outcome.failures.isEmpty)
        #expect(outcome.unchecked.count == 1)
        #expect(outcome.unchecked.first?.contains("wasn't run: HQ refuses it") == true)
    }

    @Test func aCheckThatRunsTooLongIsStopped() async throws {
        var rig = try Rig()
        rig.runner.timeout = .seconds(1)
        let started = Date()
        let result = await rig.runner.execute("sleep 30", in: rig.worktree)
        #expect(result.status != 0)
        #expect(Date().timeIntervalSince(started) < 15)
    }
}

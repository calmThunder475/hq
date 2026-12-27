import Foundation
import Testing

@testable import HQModel

@Suite("HQPaths")
struct HQPathsTests {
    private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

    @Test("defaults to Application Support and ~/HQ")
    func defaults() {
        let paths = HQPaths.resolve(environment: [:], home: home)
        #expect(paths.dataRoot.path == "/Users/someone/Library/Application Support/HQ")
        #expect(paths.workRoot.path == "/Users/someone/HQ")
        #expect(paths.database.lastPathComponent == "hq.sqlite")
        #expect(paths.hookSocket.path == "/Users/someone/Library/Application Support/HQ/run/hook.sock")
        #expect(paths.worktrees.path == "/Users/someone/HQ/worktrees")
    }

    @Test("HQ_DATA_ROOT and HQ_WORK_ROOT override both roots")
    func overrides() {
        let paths = HQPaths.resolve(
            environment: ["HQ_DATA_ROOT": "/tmp/d", "HQ_WORK_ROOT": "/tmp/w"],
            home: home
        )
        #expect(paths.dataRoot.path == "/tmp/d")
        #expect(paths.workRoot.path == "/tmp/w")
        #expect(paths.releases.path == "/tmp/w/releases")
    }

    @Test("an empty override falls back to the default")
    func emptyOverride() {
        let paths = HQPaths.resolve(environment: ["HQ_DATA_ROOT": "  ", "HQ_WORK_ROOT": ""], home: home)
        #expect(paths.dataRoot.path == "/Users/someone/Library/Application Support/HQ")
        #expect(paths.workRoot.path == "/Users/someone/HQ")
    }

    @Test("temporary roots create every folder, with run at 0700")
    func temporaryRoots() throws {
        let paths = try HQPaths.temporary()
        defer { try? FileManager.default.removeItem(at: paths.dataRoot.deletingLastPathComponent()) }
        let folders = [
            paths.logs, paths.repos, paths.worktrees, paths.scratch, paths.work, paths.backups, paths.releases,
            paths.history,
            paths.emptyHooks,
        ]
        for folder in folders {
            #expect(FileManager.default.fileExists(atPath: folder.path))
        }
        let mode = try FileManager.default.attributesOfItem(atPath: paths.run.path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }

    @Test("contains() accepts only paths inside the roots")
    func containment() {
        let paths = HQPaths(dataRoot: URL(filePath: "/tmp/d"), workRoot: URL(filePath: "/tmp/w"))
        #expect(paths.contains(URL(filePath: "/tmp/w/worktrees/goal/task")))
        #expect(paths.contains(URL(filePath: "/tmp/d")))
        #expect(!paths.contains(URL(filePath: "/tmp/w-other/file")))
        #expect(!paths.contains(URL(filePath: "/tmp/w/../escape")))
    }

    /// Guard: tests must never resolve the owner's real folders. `HQPaths.temporary()` is the only way tests get
    /// roots, so its roots must sit under the temporary folder and never under the real home locations.
    @Test("guard: test roots never touch the owner's real folders")
    func guardRealPaths() throws {
        let paths = try HQPaths.temporary()
        defer { try? FileManager.default.removeItem(at: paths.dataRoot.deletingLastPathComponent()) }
        let real = HQPaths.resolve(environment: [:])
        #expect(!real.contains(paths.dataRoot))
        #expect(!real.contains(paths.workRoot))
        #expect(paths.dataRoot.path.hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path))
    }
}

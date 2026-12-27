import Foundation
import HQModel
import Testing

@testable import HQGit

@Suite("Non-git folders")
struct FolderCopyTests {
    /// An owner folder (no git): a.txt, sub/b.txt, and a node_modules folder that must not be copied.
    func ownerFolder(_ fixture: GitFixture) throws -> URL {
        let folder = fixture.ownerRoot.appending(path: "site")
        try fixture.write("alpha\n", to: folder.appending(path: "a.txt"))
        try fixture.write("bravo\n", to: folder.appending(path: "sub/b.txt"))
        try fixture.write("x\n", to: folder.appending(path: "node_modules/x.js"))
        return folder
    }

    /// Prepares the goal and one task that edits a.txt, adds c.txt and deletes sub/b.txt, merged to the goal.
    func goalWithChanges(_ fixture: GitFixture, folder: URL) throws -> GoalRepo {
        let repo = try fixture.git.prepare(goal: "g1", kind: .folder, source: folder)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.write("alpha 2\n", to: worktree.appending(path: "a.txt"))
        try fixture.write("charlie\n", to: worktree.appending(path: "c.txt"))
        try FileManager.default.removeItem(at: worktree.appending(path: "sub/b.txt"))
        try fixture.raw.run(["add", "-A"], in: worktree)
        try fixture.raw.run(["commit", "-q", "-m", "edit"], in: worktree)
        _ = try fixture.git.mergeTask(repo, task: "t1")
        return repo
    }

    let approval = MergeApproval(approvalID: "a1", goal: "g1")

    @Test func copyIsMadeInScratchWithoutIgnoredFolders() throws {
        let fixture = try GitFixture()
        let folder = try ownerFolder(fixture)
        let before = try GitFixture.snapshot(folder)
        let repo = try fixture.git.prepare(goal: "g1", kind: .folder, source: folder)
        #expect(repo.repo == fixture.paths.scratch.appending(path: "g1/repo"))
        #expect(FileManager.default.fileExists(atPath: repo.repo.appending(path: "sub/b.txt").path))
        #expect(!FileManager.default.fileExists(atPath: repo.repo.appending(path: "node_modules").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: ".git").path))
        #expect(try GitFixture.snapshot(folder) == before)
    }

    @Test func approvedCopyBackWritesAndBacksUp() throws {
        let fixture = try GitFixture()
        let folder = try ownerFolder(fixture)
        let repo = try goalWithChanges(fixture, folder: folder)
        let preview = try fixture.git.copyBackPreview(repo)
        #expect(
            preview.changes == [
                CopyBackChange(path: "a.txt", action: .write), CopyBackChange(path: "c.txt", action: .write),
                CopyBackChange(path: "sub/b.txt", action: .delete),
            ])
        #expect(preview.conflicts.isEmpty)
        #expect(try fixture.git.copyBack(repo, approval: approval) == .copied(["a.txt", "c.txt", "sub/b.txt"]))
        #expect(fixture.read(folder.appending(path: "a.txt")) == "alpha 2\n")
        #expect(fixture.read(folder.appending(path: "c.txt")) == "charlie\n")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "sub/b.txt").path))
        let attempt = fixture.paths.backups.appending(path: "g1/attempt-1")
        #expect(fixture.read(attempt.appending(path: "files/a.txt")) == "alpha\n")
        #expect(fixture.read(attempt.appending(path: "files/sub/b.txt")) == "bravo\n")
        #expect(fixture.read(folder.appending(path: "node_modules/x.js")) == "x\n")
    }

    @Test func ownerEditedFileBecomesAConflictNeverAnOverwrite() throws {
        let fixture = try GitFixture()
        let folder = try ownerFolder(fixture)
        let repo = try goalWithChanges(fixture, folder: folder)
        try fixture.write("owner's edit\n", to: folder.appending(path: "a.txt"))
        #expect(try fixture.git.copyBackPreview(repo).conflicts == ["a.txt"])
        #expect(try fixture.git.copyBack(repo, approval: approval) == .conflicts(["a.txt"]))
        #expect(fixture.read(folder.appending(path: "a.txt")) == "owner's edit\n")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "c.txt").path))
    }

    @Test func failureAtFileNIsReconciledFromTheManifest() throws {
        let fixture = try GitFixture()
        let folder = try ownerFolder(fixture)
        let failing = HQGit(
            paths: fixture.paths, redactor: Redactor(), trash: FolderTrash(folder: fixture.trashFolder),
            fileOps: FailingFileOps(ownerRoot: fixture.ownerRoot, failAt: 2))
        let original = try GitFixture.snapshot(folder)
        let repo = try goalWithChanges(fixture, folder: folder)

        let outcome = try failing.copyBack(repo, approval: approval)
        guard case .partial(let copied, let notCopied, _) = outcome else { Issue.record("\(outcome)"); return }
        #expect(copied == ["a.txt"])
        #expect(notCopied == ["c.txt", "sub/b.txt"])
        #expect(throws: HQGitError.copyBackNeedsReconcile("attempt-1")) {
            _ = try fixture.git.copyBack(repo, approval: approval)
        }

        #expect(try fixture.git.restoreFromBackup(repo) == ["a.txt"])
        #expect(try GitFixture.snapshot(folder) == original)
        #expect(try fixture.git.copyBack(repo, approval: approval) == .copied(["a.txt", "c.txt", "sub/b.txt"]))
    }

    @Test func restoreMovesCreatedFilesAsideInsteadOfDeleting() throws {
        let fixture = try GitFixture()
        let folder = try ownerFolder(fixture)
        let repo = try goalWithChanges(fixture, folder: folder)
        _ = try fixture.git.copyBack(repo, approval: approval)
        #expect(try fixture.git.restoreFromBackup(repo) == ["a.txt", "c.txt", "sub/b.txt"])
        #expect(fixture.read(folder.appending(path: "a.txt")) == "alpha\n")
        #expect(fixture.read(folder.appending(path: "sub/b.txt")) == "bravo\n")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "c.txt").path))
        let removed = fixture.paths.backups.appending(path: "g1/attempt-1/removed/c.txt")
        #expect(fixture.read(removed) == "charlie\n")
    }

    @Test func copyLimitsAreEnforced() throws {
        let fixture = try GitFixture()
        var git = fixture.git
        git.copyLimits.maxFiles = 1
        #expect(throws: HQGitError.copyLimit("more than 1 files")) {
            _ = try git.prepare(goal: "g1", kind: .folder, source: try ownerFolder(fixture))
        }
        #expect(!FileManager.default.fileExists(atPath: fixture.paths.scratch.appending(path: "g1").path))
    }
}

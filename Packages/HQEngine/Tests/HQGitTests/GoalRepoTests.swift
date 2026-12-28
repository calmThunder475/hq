import Foundation
import HQModel
import Testing

@testable import HQGit

@Suite("Git goals")
struct GoalRepoTests {
    @Test func cloneIsIsolatedFromTheOwnersRepo() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let before = try GitFixture.snapshot(owner.appending(path: ".git"))
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.commit("let x = 2\n", to: "Sources/App.swift", in: worktree)
        #expect(try fixture.git.mergeTask(repo, task: "t1") != .conflicts([]))
        _ = try fixture.git.preflight(repo)

        #expect(try GitFixture.snapshot(owner.appending(path: ".git")) == before, "the owner's .git is unchanged")
        #expect(!FileManager.default.fileExists(atPath: fixture.ownerRoot.appending(path: "HOOK-RAN").path))
        let hooksPath = try fixture.raw.run(["config", "--get", "core.hooksPath"], in: repo.repo).output
        #expect(hooksPath == fixture.paths.emptyHooks.path)
        let objects = try FileManager.default.subpathsOfDirectory(
            atPath: repo.repo.appending(path: ".git/objects").path)
        for object in objects where object.count == 41 {  // "ab/cdef…" loose objects
            let attributes = try FileManager.default.attributesOfItem(
                atPath: repo.repo.appending(path: ".git/objects/\(object)").path)
            #expect((attributes[.referenceCount] as? Int) == 1, "no hard links into the owner's .git")
        }
    }

    @Test func aPushFromTheCloneNeverReachesTheOwnersRepo() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let before = try fixture.owner(["rev-parse", "main"], in: owner).output
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.commit("let x = 2\n", to: "Sources/App.swift", in: worktree)
        let push = try fixture.raw.run(["push", "origin", "HEAD:main"], in: worktree, allowFailure: true)
        #expect(push.status != 0)
        #expect(try fixture.owner(["rev-parse", "main"], in: owner).output == before)
        let fetch = try fixture.raw.run(["fetch", "-q", "origin"], in: repo.repo, allowFailure: true)
        #expect(fetch.status == 0, "fetching from the owner's repo still works")
    }

    @Test func preflightRefusesDirtyTreesAndOperationsInProgress() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        #expect(try fixture.git.preflight(repo).canMerge)

        try fixture.write("changed\n", to: owner.appending(path: "README.md"))
        #expect(try fixture.git.preflight(repo).problems == [.uncommittedChanges(["README.md"])])
        #expect(
            PreflightProblem.uncommittedChanges(["README.md"]).description
                == "Your repo has uncommitted changes in 1 file.")
        try fixture.owner(["checkout", "-q", "--", "README.md"], in: owner)

        let head = try fixture.owner(["rev-parse", "HEAD"], in: owner).output
        try fixture.write(head + "\n", to: owner.appending(path: ".git/MERGE_HEAD"))
        #expect(try fixture.git.preflight(repo).problems == [.operationInProgress("merge")])
        try FileManager.default.removeItem(at: owner.appending(path: ".git/MERGE_HEAD"))

        try FileManager.default.createDirectory(
            at: owner.appending(path: ".git/rebase-merge"), withIntermediateDirectories: true)
        #expect(try fixture.git.preflight(repo).problems == [.operationInProgress("rebase")])
        #expect {
            try fixture.git.mergeIntoOwner(
                repo, approval: MergeApproval(approvalID: "a1", goal: "g1"), way: .into("main"))
        } throws: { error in
            error as? HQGitError == .preflightRefused([.operationInProgress("rebase")])
        }
        try FileManager.default.removeItem(at: owner.appending(path: ".git/rebase-merge"))

        try fixture.owner(["checkout", "-q", "--detach"], in: owner)
        #expect(try fixture.git.preflight(repo).problems == [.detachedHead])
    }

    @Test func approvedMergeLandsInTheOwnersBranch() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.commit("new\n", to: "Sources/New.swift", in: worktree)
        _ = try fixture.git.mergeTask(repo, task: "t1")
        try fixture.write("notes\n", to: owner.appending(path: "NOTES.md"))
        try fixture.owner(["add", "NOTES.md"], in: owner)
        try fixture.owner(["-c", "core.hooksPath=/dev/null", "commit", "-q", "-m", "owner work"], in: owner)

        let check = try fixture.git.preflight(repo)
        #expect(check.branch == "main")
        #expect(check.ahead == 2)  // the task commit and its merge commit
        #expect(check.behind == 1)
        #expect(try fixture.git.diffStats(repo) == [FileStat(path: "Sources/New.swift", added: 1, removed: 0)])

        let approval = MergeApproval(approvalID: "a1", goal: "g1")
        #expect(throws: HQGitError.behind(1), "the owner's newer commit comes in first, on HQ's side") {
            try fixture.git.mergeIntoOwner(repo, approval: approval, way: .into("main"))
        }
        let (caughtUp, conflicts) = try fixture.git.bringInOwnersCommits(repo)
        #expect(conflicts.isEmpty)
        #expect(try fixture.git.diffStats(caughtUp).map(\.path) == ["Sources/New.swift"], "only what HQ changed")
        let outcome = try fixture.git.mergeIntoOwner(caughtUp, approval: approval, way: .into("main"))
        guard case .merged = outcome else { Issue.record("expected a merge, got \(outcome)"); return }
        #expect(fixture.read(owner.appending(path: "Sources/New.swift")) == "new\n")
        #expect(try fixture.owner(["rev-parse", "--verify", "--quiet", "hq/g1/main"], in: owner).status == 0)
        #expect(
            throws: HQGitError.invalidName("other"),
            performing: {
                try fixture.git.mergeIntoOwner(
                    repo, approval: MergeApproval(approvalID: "a2", goal: "other"), way: .branch)
            })
    }

    @Test func conflictingTaskMergeIsAbortedAndListed() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: try fixture.ownerRepo())
        let first = try fixture.git.addWorktree(repo, task: "t1")
        let second = try fixture.git.addWorktree(repo, task: "t2")
        try fixture.commit("one\n", to: "README.md", in: first)
        try fixture.commit("two\n", to: "README.md", in: second)
        guard case .merged = try fixture.git.mergeTask(repo, task: "t1") else { Issue.record("t1"); return }
        #expect(try fixture.git.mergeTask(repo, task: "t2") == .conflicts(["README.md"]))
        #expect(try fixture.raw.run(["status", "--porcelain"], in: repo.goalWorktree).output.isEmpty)
    }

    @Test func undeclaredFilesAreFound() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: try fixture.ownerRepo())
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.commit("let x = 3\n", to: "Sources/App.swift", in: worktree)
        try fixture.commit("doc\n", to: "docs/x.md", in: worktree)
        let changed = try fixture.git.changedFiles(repo, task: "t1")
        #expect(changed == ["Sources/App.swift", "docs/x.md"])
        #expect(HQGit.undeclared(changed, touches: ["Sources/**"]) == ["docs/x.md"])
        #expect(HQGit.undeclared(changed, touches: []).isEmpty)
    }

    @Test func noWorkspaceGoalsCompleteInPlace() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        #expect(repo.repo == fixture.paths.work.appending(path: "g1"))
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.commit("print(1)\n", to: "main.swift", in: worktree)
        _ = try fixture.git.mergeTask(repo, task: "t1")
        try fixture.git.completeWorkGoal(repo)
        #expect(fixture.read(repo.repo.appending(path: "main.swift")) == "print(1)\n")

        var logged: [GuardAction] = []
        try fixture.git.retire(repo) { logged.append($0) }
        #expect(FileManager.default.fileExists(atPath: repo.repo.path), "the work folder stays in place")
        #expect(!FileManager.default.fileExists(atPath: fixture.paths.worktrees.appending(path: "g1").path))
        #expect(logged.contains(.pruneWorktrees(repo.repo)))
    }

    @Test func retiringLogsFirstBundlesThenTrashes() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        _ = try fixture.git.addWorktree(repo, task: "t1")
        var logged: [GuardAction] = []
        let actions = try fixture.git.retire(repo) { action in
            // The dry run: when each step is logged, none has run yet.
            #expect(FileManager.default.fileExists(atPath: repo.repo.path))
            logged.append(action)
        }
        #expect(logged == actions)
        let bundle = fixture.paths.history.appending(path: "g1.bundle")
        #expect(actions.first == .writeBundle(bundle))
        let heads = try fixture.raw.run(["bundle", "list-heads", bundle.path], in: fixture.paths.history).output
        #expect(heads.contains("refs/heads/hq/g1/main"))
        #expect(!FileManager.default.fileExists(atPath: repo.repo.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.trashFolder.path).count == 2)
        #expect(FileManager.default.fileExists(atPath: owner.path))
    }

    @Test func guardRefusesAnythingOutsideHQ() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        var repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        repo.repo = owner  // a corrupted record pointing at the owner's own repo
        var logged: [GuardAction] = []
        #expect(throws: HQGitError.outsideHQ(owner.path)) { try fixture.git.retire(repo) { logged.append($0) } }
        #expect(logged.isEmpty, "nothing is logged or run when any step is outside")
        #expect(FileManager.default.fileExists(atPath: owner.appending(path: ".git").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.trashFolder.path).isEmpty)

        let link = fixture.paths.work.appending(path: "escape")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: owner)
        #expect(!PathGuard(paths: fixture.paths).isInside(link.appending(path: "README.md")))
    }

    @Test func theEvalAndLiveTestVariablesTurnOnEvalMode() {
        #expect(WorkspacePolicy(environment: ["HQ_EVAL": "1"]).evalMode)
        #expect(WorkspacePolicy(environment: ["HQ_LIVE_CLAUDE": "1"]).evalMode)
        #expect(!WorkspacePolicy(environment: ["HQ_EVAL": "0"]).evalMode)
        #expect(!WorkspacePolicy(environment: [:]).evalMode)
    }

    @Test func evalModeRefusesWorkspacesOutsideHQ() throws {
        let fixture = try GitFixture(policy: WorkspacePolicy(evalMode: true))
        let owner = try fixture.ownerRepo()
        #expect(throws: HQGitError.workspaceRefused(owner.path)) {
            _ = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        }
        let inside = fixture.paths.work.appending(path: "fixture-folder")
        try fixture.write("a\n", to: inside.appending(path: "a.txt"))
        #expect(try fixture.git.prepare(goal: "g2", kind: .folder, source: inside).kind == .folder)
    }

    /// Trial finding 27e: the owner's copy is one new folder; what is there already stays as it is.
    @Test func theOwnersCopyOfTheWorkOnlyAddsAFolder() throws {
        let fixture = try GitFixture(), manager = FileManager.default
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try manager.createSymbolicLink(
            at: worktree.appending(path: "link"), withDestinationURL: URL(filePath: "/etc/hosts"))
        try fixture.commit("print(1)\n", to: "Sources/caf\u{e9} main.swift", in: worktree)
        _ = try fixture.git.mergeTask(repo, task: "t1")
        try fixture.git.completeWorkGoal(repo)
        #expect(try fixture.git.workFiles(repo) == ["Sources/caf\u{e9} main.swift"])

        let owner = try fixture.ownerRepo(), before = try GitFixture.snapshot(owner)
        let copy = try fixture.git.copyWork(repo, into: owner, as: "Recipe planner")
        #expect(fixture.read(copy.appending(path: "Sources/caf\u{e9} main.swift")) == "print(1)\n")
        #expect(try manager.contentsOfDirectory(atPath: copy.path) == ["Sources"])
        let after = try GitFixture.snapshot(owner).filter { !$0.key.hasPrefix("Recipe planner") }
        #expect(after == before, "nothing of the owner's changed, and nothing was committed")

        #expect(throws: HQGitError.alreadyExists(copy.path)) {
            try fixture.git.copyWork(repo, into: owner, as: "Recipe planner")
        }
        for name in ["", "../out", ".git"] {
            #expect(throws: HQGitError.invalidName(name)) { try fixture.git.copyWork(repo, into: owner, as: name) }
        }
        let theirs = try fixture.git.prepare(goal: "g2", kind: .git, source: owner)
        #expect(throws: HQGitError.wrongKind(expected: .none, actual: .git)) {
            try fixture.git.copyWork(theirs, into: owner, as: "x")
        }
    }

    @Test func staleIndexLockIsRemovedOnlyWhenFree() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        let lockPath = try fixture.raw.run(["rev-parse", "--git-path", "index.lock"], in: worktree).output
        let lock = lockPath.hasPrefix("/") ? URL(filePath: lockPath) : worktree.appending(path: lockPath)
        try fixture.write("", to: lock)
        let held = HQGit(paths: fixture.paths, redactor: Redactor(), lockProbe: FixedLockProbe(held: true))
        #expect(try held.recoverIndexLock(in: worktree) == false)
        #expect(FileManager.default.fileExists(atPath: lock.path))
        #expect(try fixture.git.recoverIndexLock(in: worktree) == true)
        #expect(!FileManager.default.fileExists(atPath: lock.path))
    }

    @Test func gitFailuresCarryCodesAndAreRedacted() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        let secret = "sk-ant-api03-" + String(repeating: "a", count: 40)
        #expect {
            try fixture.raw.run(["rev-parse", "--verify", secret], in: repo.repo)
        } throws: { error in
            guard let failure = error as? GitFailure else { return false }
            return failure.exitCode != 0 && !failure.description.contains(secret)
                && failure.description.hasPrefix("HQ-GIT-")
        }
        #expect(GitFailure.kind(for: "fatal: Unable to create '/x/.git/index.lock': File exists.") == .lockedIndex)
        #expect(GitFailure.kind(for: "error: No space left on device") == .diskFull)
        #expect(GitFailure.kind(for: "fatal: bad revision 'nope'") == .badRef)
        #expect(throws: HQGitError.invalidName("Bad Name")) {
            _ = try fixture.git.prepare(goal: "Bad Name", kind: .none)
        }
    }
}

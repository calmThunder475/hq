import Foundation
import HQModel
import Testing

@testable import HQGit

/// Trial-run finding 4 and 5: HQ commits a task's work itself; coverage files never get in; a task branch made
/// before its dependencies finished catches up with the goal branch.
@Suite("HQ's task commits")
struct TaskCommitTests {
    @Test func hqCommitsTheWorkWithTheEmployeeAsAuthorAndNeverTheCoverageFiles() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        #expect(try fixture.git.commitsAhead(repo, task: "t1") == 0)
        #expect(
            try fixture.git.commitTask(worktree, message: "t1: nothing", author: HQGit.author(role: "qa-engineer"))
                == nil)
        try fixture.write("<h1>Hi</h1>\n", to: worktree.appending(path: "index.html"))
        try fixture.write("coverage", to: worktree.appending(path: "default.profraw"))
        let commit = try #require(
            try fixture.git.commitTask(
                worktree, message: "t1: Build the page", author: HQGit.author(role: "frontend-developer")))
        #expect(!commit.isEmpty)
        #expect(try fixture.git.commitsAhead(repo, task: "t1") == 1)
        let author = try fixture.raw.run(["log", "-1", "--format=%an <%ae>|%s"], in: worktree).output
        #expect(author == "Frontend developer (HQ) <frontend-developer@hq.invalid>|t1: Build the page")
        let files = try fixture.raw.run(["show", "--name-only", "--format=", "HEAD"], in: worktree).lines
        #expect(files == ["index.html"], "default.profraw is excluded")
        #expect(try fixture.git.isClean(worktree))
        #expect(HQGit.author(role: "ceo") == "CEO (HQ) <ceo@hq.invalid>")
    }

    /// The inspector's "files changed": commits, unsaved edits and new files, from where the branch began.
    @Test func whatATaskHasChangedSoFar() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        #expect(try fixture.git.liveChanges(repo, worktree: worktree).isEmpty)
        try fixture.write("one\ntwo\n", to: worktree.appending(path: "a.txt"))
        try fixture.git.commitTask(worktree, message: "t1: a", author: HQGit.author(role: "qa-engineer"))
        try fixture.write("one\nthree\nfour\n", to: worktree.appending(path: "a.txt"))
        try fixture.write("new\n", to: worktree.appending(path: "h\u{E9}.txt"))
        let changes = try fixture.git.liveChanges(repo, worktree: worktree)
        #expect(changes == [FileStat(path: "a.txt", added: 3, removed: 0), FileStat(path: "h\u{E9}.txt", removed: 0)])
        #expect(changes.map(\.isNew) == [false, true])
        #expect(throws: (any Error).self) {
            try fixture.git.liveChanges(repo, worktree: URL(filePath: "/private/tmp"))
        }
    }

    /// Replay reads the commits from the goal's repo, and from its bundle once the repo is gone.
    @Test func commitsAndTheirChangesOutliveTheRepo() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: fixture.ownerRepo())
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        for text in ["one\ntwo\n", "one\n2\nthree\n"] {
            try fixture.write(text, to: worktree.appending(path: "a.txt"))
            #expect(
                try fixture.git.liveDiff(repo, worktree: worktree, file: "a.txt").isEmpty == text.hasPrefix("one\nt"))
            try fixture.git.commitTask(worktree, message: "t1: a", author: HQGit.author(role: "qa-engineer"))
        }
        let commits = try fixture.git.commits(repo, task: "t1")
        #expect(commits.count == 2 && commits[1].files == [FileStat(path: "a.txt", added: 2, removed: 1)])
        let before = try fixture.git.diff(repo, commit: commits[1].id, file: "a.txt")
        #expect(before.map(\.text) == ["one", "two", "2", "three"])
        #expect(before.map(\.kind) == [.same, .removed, .added, .added] && before.map(\.number) == [1, 2, 2, 3])
        try fixture.git.retire(repo) { _ in }
        #expect(!FileManager.default.fileExists(atPath: repo.repo.path))
        #expect(try fixture.git.commits(repo, task: "t1") == commits)
        #expect(try fixture.git.diff(repo, commit: commits[1].id, file: "a.txt") == before)
        #expect(try fixture.git.diff(repo, commit: "--output=/tmp/x", file: "a.txt").isEmpty)
    }

    @Test func aTaskBranchMadeEarlyCatchesUpWithItsFinishedDependencies() throws {
        let fixture = try GitFixture()
        let repo = try fixture.git.prepare(goal: "g1", kind: .none)
        let early = try fixture.git.addWorktree(repo, task: "t2")
        let first = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.write("body {}\n", to: first.appending(path: "styles.css"))
        try fixture.git.commitTask(first, message: "t1: styles", author: HQGit.author(role: "frontend-developer"))
        guard case .merged = try fixture.git.mergeTask(repo, task: "t1") else {
            Issue.record("t1 didn't merge")
            return
        }
        #expect(!FileManager.default.fileExists(atPath: early.appending(path: "styles.css").path))
        guard case .merged = try fixture.git.catchUp(repo, task: "t2", worktree: early) else {
            Issue.record("t2 didn't catch up")
            return
        }
        #expect(FileManager.default.fileExists(atPath: early.appending(path: "styles.css").path))
        #expect(try fixture.git.commitsAhead(repo, task: "t2") == 0, "catching up adds nothing of t2's own")

        // A branch with its own work gets a merge commit, which still doesn't count as t2's work.
        try fixture.write("x\n", to: early.appending(path: "t2.txt"))
        try fixture.git.commitTask(early, message: "t2: own", author: HQGit.author(role: "backend-developer"))
        let third = try fixture.git.addWorktree(repo, task: "t3")
        try fixture.write("y\n", to: third.appending(path: "t3.txt"))
        try fixture.git.commitTask(third, message: "t3", author: HQGit.author(role: "backend-developer"))
        _ = try fixture.git.mergeTask(repo, task: "t3")
        _ = try fixture.git.catchUp(repo, task: "t2", worktree: early)
        #expect(FileManager.default.fileExists(atPath: early.appending(path: "t3.txt").path))
        #expect(try fixture.git.commitsAhead(repo, task: "t2") == 1)
    }
}

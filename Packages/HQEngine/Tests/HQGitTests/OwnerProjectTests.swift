import Foundation
import HQModel
import Testing

@testable import HQGit

/// The owner's projects (owner change 23): what may be opened, what is never copied, and what Merge may change.
@Suite("The owner's projects")
struct OwnerProjectTests {
    let approval = MergeApproval(approvalID: "a1", goal: "g1")

    func allowing(_ fixture: GitFixture, _ access: ProjectAccess?) -> HQGit {
        var git = fixture.git
        git.access = { _ in access }
        return git
    }

    /// An owner repo with secrets, a build folder and an ignored file in it.
    func repoWithSecrets(_ fixture: GitFixture) throws -> URL {
        let repo = try fixture.ownerRepo()
        try fixture.write("TOKEN=abc\n", to: repo.appending(path: ".env"))
        try fixture.write("{}\n", to: repo.appending(path: "conf [1]/secrets #a.json"))
        try fixture.write("built\n", to: repo.appending(path: "dist/app.js"))
        try fixture.write("deploy-token.txt\n", to: repo.appending(path: ".gitignore"))
        try fixture.write("t\n", to: repo.appending(path: "deploy-token.txt"))
        try fixture.owner(["add", "-Af", "."], in: repo)
        try fixture.owner(["commit", "-q", "--no-verify", "-m", "all"], in: repo)
        return repo
    }

    @Test func withoutAGrantNothingIsRead() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let git = allowing(fixture, nil)
        #expect(throws: HQGitError.notGranted(owner.path)) { try git.prepare(goal: "g1", kind: .git, source: owner) }
        #expect(throws: HQGitError.notGranted(owner.path)) { try git.prepare(goal: "g1", kind: .folder, source: owner) }
        #expect(throws: HQGitError.notGranted(owner.path)) { try git.fingerprint(owner, kind: .git) }
        #expect(throws: HQGitError.notGranted(owner.path)) { try git.uncommitted(in: owner) }
        #expect(!FileManager.default.fileExists(atPath: fixture.paths.repos.appending(path: "g1").path))
    }

    @Test func readOnlyNeverChangesAnything() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let before = try GitFixture.snapshot(owner)
        let git = allowing(fixture, .readOnly)
        let repo = try git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try git.addWorktree(repo, task: "t1")
        try fixture.commit("new\n", to: "New.swift", in: worktree)
        _ = try git.mergeTask(repo, task: "t1")
        for way in [MergeWay.branch, .into("main")] {
            #expect(throws: HQGitError.readOnly(owner.path)) {
                try git.mergeIntoOwner(repo, approval: approval, way: way)
            }
        }
        #expect(try GitFixture.snapshot(owner) == before)
    }

    @Test func secretsStayInTheCommitsAndNeverBecomeFiles() throws {
        let fixture = try GitFixture()
        let owner = try repoWithSecrets(fixture)
        let git = fixture.git
        let repo = try git.prepare(goal: "g1", kind: .git, source: owner)
        #expect(repo.leftOutCount == 4)
        #expect(repo.leftOut?.ownPatterns == ["deploy-token.txt"])
        let worktree = try git.addWorktree(repo, task: "t1")
        for folder in [repo.goalWorktree, worktree] {
            let files = try GitFixture.snapshot(folder).keys.filter { $0 != ".git" }.sorted()
            #expect(files == [".gitignore", "README.md", "Sources/App.swift"])
        }
        // An employee's file at such a path never becomes a commit, and the owner's stays as it is.
        try fixture.write("TOKEN=mine\n", to: worktree.appending(path: ".env"))
        try fixture.write("more\n", to: worktree.appending(path: "README.md"))
        _ = try git.commitTask(worktree, message: "work", author: HQGit.author(role: "tech-lead"))
        _ = try git.mergeTask(repo, task: "t1")
        #expect(try git.diffStats(repo).map(\.path) == ["README.md"])
        #expect(try git.mergeIntoOwner(repo, approval: approval, way: .into("main")) != .conflicts([]))
        #expect(fixture.read(owner.appending(path: ".env")) == "TOKEN=abc\n")
        #expect(fixture.read(owner.appending(path: "dist/app.js")) == "built\n")
    }

    @Test func theFactsNameNoSecrets() throws {
        let fixture = try GitFixture()
        let owner = try repoWithSecrets(fixture)
        try fixture.write("// TODO: log in\n", to: owner.appending(path: "Sources/Login.swift"))
        try fixture.write("TODO: hide me\n", to: owner.appending(path: ".env"))
        try fixture.owner(["add", "-A"], in: owner)
        try fixture.owner(["commit", "-q", "--no-verify", "-m", "login started"], in: owner)
        try fixture.write("x\n", to: owner.appending(path: "Draft.swift"))
        try fixture.write("TOKEN=2\n", to: owner.appending(path: ".env"))
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        let facts = try fixture.git.facts(repo)
        #expect(facts.contains("login started") && facts.contains("Sources/Login.swift:1:// TODO: log in"))
        #expect(facts.contains("Draft.swift") && facts.contains("- main ("))
        #expect(!facts.contains(".env") && !facts.contains("hide me") && !facts.contains("secrets"))
    }

    @Test func aFileTheOwnerAllowedIsThereForTheRunOnly() throws {
        let fixture = try GitFixture()
        let owner = try repoWithSecrets(fixture)
        let git = fixture.git
        let repo = try git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try git.addWorktree(repo, task: "t1")
        #expect(try git.placeAllowed(".env", repo, in: worktree))
        #expect(fixture.read(worktree.appending(path: ".env")) == "TOKEN=abc\n")
        try git.removeAllowed(".env", from: worktree)
        #expect(!FileManager.default.fileExists(atPath: worktree.appending(path: ".env").path))
        #expect(try git.isClean(worktree))
        #expect(throws: HQGitError.outsideHQ("../x")) { try git.placeAllowed("../x", repo, in: worktree) }
        #expect(throws: HQGitError.outsideHQ(".git/config")) { try git.placeAllowed(".git/config", repo, in: worktree) }
        // A link that leads out of the project is never followed.
        try fixture.write("far\n", to: fixture.ownerRoot.appending(path: "far.txt"))
        try FileManager.default.createSymbolicLink(
            at: owner.appending(path: "id_link"), withDestinationURL: fixture.ownerRoot.appending(path: "far.txt"))
        #expect(throws: HQGitError.outsideHQ("id_link")) { try git.placeAllowed("id_link", repo, in: worktree) }
    }

    /// A goal that changes README.md and takes Sources/App.swift away.
    func goal(_ fixture: GitFixture, _ owner: URL) throws -> GoalRepo {
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try FileManager.default.removeItem(at: worktree.appending(path: "Sources/App.swift"))
        try fixture.commit("changed\n", to: "README.md", in: worktree)
        _ = try fixture.git.mergeTask(repo, task: "t1")
        return repo
    }

    @Test func mergeBacksUpWhatItReplacesAndTrashesWhatItRemoves() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try goal(fixture, owner)
        guard case .merged = try fixture.git.mergeIntoOwner(repo, approval: approval, way: .into("main")) else {
            Issue.record("not merged")
            return
        }
        #expect(fixture.read(owner.appending(path: "README.md")) == "changed\n")
        let attempt = fixture.paths.backups.appending(path: "g1/attempt-1")
        #expect(fixture.read(attempt.appending(path: "files/README.md")) == "hello\n")
        #expect(fixture.read(attempt.appending(path: "files/Sources/App.swift")) == "let x = 1\n")
        let trashed = try GitFixture.snapshot(fixture.trashFolder).values.map { String(bytes: $0, encoding: .utf8) }
        #expect(trashed == ["let x = 1\n"])
    }

    @Test func asABranchTheOwnersFilesAndUncommittedWorkStay() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try goal(fixture, owner)
        try fixture.write("my own edit\n", to: owner.appending(path: "README.md"))
        try fixture.write("mine\n", to: owner.appending(path: "Untracked.txt"))
        let before = try GitFixture.snapshot(owner).filter { !$0.key.hasPrefix(".git/") }
        #expect(throws: HQGitError.preflightRefused([.uncommittedChanges(["README.md"])])) {
            try fixture.git.mergeIntoOwner(repo, approval: approval, way: .into("main"))
        }
        #expect(try fixture.git.uncommitted(in: owner).sorted() == ["README.md", "Untracked.txt"])
        _ = try fixture.git.mergeIntoOwner(repo, approval: approval, way: .branch)
        #expect(try GitFixture.snapshot(owner).filter { !$0.key.hasPrefix(".git/") } == before)
        #expect(try fixture.owner(["show", "hq/g1/main:README.md"], in: owner).output == "changed")
        #expect(try fixture.owner(["symbolic-ref", "--short", "HEAD"], in: owner).output == "main")
    }

    @Test func anotherBranchOfTheOwnersIsNeverReplaced() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try goal(fixture, owner)
        try fixture.owner(["checkout", "-q", "-b", "hq/g1/main"], in: owner)
        try fixture.write("theirs\n", to: owner.appending(path: "T.md"))
        try fixture.owner(["add", "-A"], in: owner)
        try fixture.owner(["commit", "-q", "--no-verify", "-m", "theirs"], in: owner)
        try fixture.owner(["checkout", "-q", "main"], in: owner)
        #expect(throws: HQGitError.branchExists("hq/g1/main")) {
            try fixture.git.mergeIntoOwner(repo, approval: approval, way: .branch)
        }
        #expect(throws: HQGitError.preflightRefused([.otherBranch("main")])) {
            try fixture.git.mergeIntoOwner(repo, approval: approval, way: .into("feature"))
        }
    }

    @Test func anUntrackedFileInTheWayIsNeverOverwritten() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try fixture.git.prepare(goal: "g1", kind: .git, source: owner)
        let worktree = try fixture.git.addWorktree(repo, task: "t1")
        try fixture.commit("hq\n", to: "Notes.md", in: worktree)
        _ = try fixture.git.mergeTask(repo, task: "t1")
        try fixture.write("mine\n", to: owner.appending(path: "Notes.md"))
        #expect(
            try fixture.git.mergeIntoOwner(repo, approval: approval, way: .into("main")) == .conflicts(["Notes.md"]))
        #expect(fixture.read(owner.appending(path: "Notes.md")) == "mine\n")
    }

    @Test func aConflictWithNewerCommitsIsShownAndChangesNothing() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try goal(fixture, owner)
        try fixture.write("owner's\n", to: owner.appending(path: "README.md"))
        try fixture.write("K=1\n", to: owner.appending(path: ".env"))
        try fixture.owner(["add", "-A"], in: owner)
        try fixture.owner(["commit", "-q", "--no-verify", "-m", "newer"], in: owner)
        let before = try GitFixture.snapshot(owner)
        let (same, conflicts) = try fixture.git.bringInOwnersCommits(repo)
        #expect(conflicts == ["README.md"] && same == repo)
        #expect(fixture.read(repo.goalWorktree.appending(path: "README.md")) == "changed\n")
        #expect(!FileManager.default.fileExists(atPath: repo.goalWorktree.appending(path: ".env").path))
        #expect(try GitFixture.snapshot(owner) == before)
    }

    @Test func newSecretsInNewerCommitsStayOutToo() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        let repo = try goal(fixture, owner)
        try fixture.write("K=1\n", to: owner.appending(path: ".env"))
        try fixture.write("ok\n", to: owner.appending(path: "Other.md"))
        try fixture.owner(["add", "-A"], in: owner)
        try fixture.owner(["commit", "-q", "--no-verify", "-m", "newer"], in: owner)
        let (after, conflicts) = try fixture.git.bringInOwnersCommits(repo)
        #expect(conflicts.isEmpty && after.leftOutCount == 1)
        #expect(fixture.read(repo.goalWorktree.appending(path: "Other.md")) == "ok\n")
        #expect(!FileManager.default.fileExists(atPath: repo.goalWorktree.appending(path: ".env").path))
        #expect(try fixture.git.diffStats(after).map(\.path) == ["README.md", "Sources/App.swift"])
    }

    @Test func aLookOpensNothingAndNoticesChanges() throws {
        let fixture = try GitFixture()
        let owner = try repoWithSecrets(fixture)
        let look = try fixture.git.look(at: owner)
        #expect(look.kind == .git && look.files == 3 && look.leftOut == 4 && look.branch == "main")
        #expect(look.uncommitted == 0)
        let mark = try fixture.git.fingerprint(owner, kind: .git)
        #expect(try fixture.git.fingerprint(owner, kind: .git) == mark)
        try fixture.owner(["commit", "-q", "--no-verify", "--allow-empty", "-m", "more"], in: owner)
        #expect(try fixture.git.fingerprint(owner, kind: .git) != mark)

        let papers = fixture.ownerRoot.appending(path: "papers")
        try fixture.write("one\n", to: papers.appending(path: "a.md"))
        try fixture.write("p\n", to: papers.appending(path: "passwords.txt"))
        let plain = try fixture.git.look(at: papers)
        #expect(plain.kind == .folder && plain.files == 1 && plain.leftOut == 1)
        let first = try fixture.git.fingerprint(papers, kind: .folder)
        try fixture.write("other\n", to: papers.appending(path: "passwords.txt"))
        #expect(try fixture.git.fingerprint(papers, kind: .folder) == first, "a left-out file isn't looked at")
        try fixture.write("one and two\n", to: papers.appending(path: "a.md"))
        #expect(try fixture.git.fingerprint(papers, kind: .folder) != first)
    }

    @Test func discardLeavesTheFolderExactlyAsItWas() throws {
        let fixture = try GitFixture()
        let owner = try fixture.ownerRepo()
        try fixture.write("draft\n", to: owner.appending(path: "README.md"))
        let before = try GitFixture.snapshot(owner)
        let repo = try goal(fixture, owner)
        try fixture.git.retire(repo) { _ in }
        #expect(try GitFixture.snapshot(owner) == before)
    }
}

import Foundation
import HQModel

/// The owner's click on Merge for a project under git (owner change 23): HQ's commits go in as a branch or into the
/// branch the owner is on. What it changes is backed up first, and what it takes away goes to the Trash.
extension HQGit {
    /// Uncommitted work in the owner's repo, new files included; read only, and never stashed, reset or checked out.
    /// Names of files HQ leaves out are not repeated.
    public func uncommitted(in source: URL) throws -> [String] {
        try requireAccess(source)
        let patterns = Self.patterns(of: source)
        return try attempt {
            let fields = try git.runInOwnerRepo(
                ["status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=all"], in: source
            ).stdout.split(separator: "\0").map(String.init)
            return fields.map { String($0.dropFirst(3)) }.filter { patterns.why($0) == nil }
        }
    }

    public func mergeIntoOwner(_ repo: GoalRepo, approval: MergeApproval, way: MergeWay) throws -> MergeOutcome {
        guard approval.goal == repo.goal else { throw HQGitError.invalidName(approval.goal) }
        let check = try preflight(repo)
        guard let source = repo.source, FileManager.default.fileExists(atPath: source.path) else {
            throw HQGitError.preflightRefused(check.problems)
        }
        try requireAccess(source, toChange: true)
        if case .into(let branch) = way {
            guard check.canMerge else { throw HQGitError.preflightRefused(check.problems) }
            // The owner switched branches while the sheet was open: ask again, never guess.
            guard check.branch == branch else { throw HQGitError.preflightRefused([.otherBranch(check.branch ?? "")]) }
            guard check.behind == 0 else { throw HQGitError.behind(check.behind) }
            let clashes = try untrackedClashes(repo, in: source)
            guard clashes.isEmpty else { return .conflicts(clashes) }
        }
        return try attempt {
            try bringBranch(repo, into: source)
            guard case .into = way else {
                return .merged(commit: try git.run(["rev-parse", repo.goalBranch], in: repo.repo).output)
            }
            let removed = try backUp(repo, from: source)
            let outcome = try merge(
                repo.goalBranch, message: "Merge HQ goal \(repo.goal)", in: source, owner: true)
            if case .merged = outcome { for copy in removed { try trash.trash(copy) } }
            return outcome
        }
    }

    /// Fetches the goal branch into the owner's repo. Never forced: a branch of theirs with that name stays.
    private func bringBranch(_ repo: GoalRepo, into source: URL) throws {
        let reference = "refs/heads/\(repo.goalBranch)"
        let there = try git.runInOwnerRepo(
            ["rev-parse", "--verify", "--quiet", reference], in: source, allowFailure: true)
        let wanted = try git.run(["rev-parse", repo.goalBranch], in: repo.repo).output
        if there.status == 0, there.output != wanted {
            let isOlder = try git.run(
                ["merge-base", "--is-ancestor", there.output, wanted], in: repo.repo, allowFailure: true)
            guard isOlder.status == 0 else { throw HQGitError.branchExists(repo.goalBranch) }
        }
        try git.runInOwnerRepo(
            ["fetch", "-q", "--no-tags", "--no-write-fetch-head", repo.repo.path, "\(repo.goalBranch):\(reference)"],
            in: source)
    }

    /// New files the goal adds where the owner has a file of their own that git doesn't know.
    private func untrackedClashes(_ repo: GoalRepo, in source: URL) throws -> [String] {
        try changes(repo).filter { change in
            guard change.action == .write else { return false }
            let known = try git.runInOwnerRepo(
                ["ls-files", "--error-unmatch", "--", change.path], in: source, allowFailure: true)
            guard known.status != 0 else { return false }
            return FileManager.default.fileExists(atPath: try ownerFile(change.path, in: source).path)
        }.map(\.path)
    }

    /// The files between the goal's start and its end.
    func changes(_ repo: GoalRepo) throws -> [CopyBackChange] {
        let fields = try attempt {
            try git.run(
                ["diff", "--name-status", "--no-renames", "-z", repo.baseCommit, repo.goalBranch], in: repo.repo
            ).stdout.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        }
        return stride(from: 0, to: fields.count - 1, by: 2).map { index in
            CopyBackChange(path: fields[index + 1], action: fields[index].hasPrefix("D") ? .delete : .write)
        }
    }

    /// Copies every file the merge replaces or takes away to `~/HQ/backups/<goal>/attempt-N/files`. The returned
    /// copies are of the files it takes away, for the Trash.
    private func backUp(_ repo: GoalRepo, from source: URL) throws -> [URL] {
        let folder = paths.backups.appending(path: repo.goal)
        let attempt = folder.appending(path: "attempt-\(try attemptFolders(folder).count + 1)")
        try guardian.require(attempt)
        var removed: [URL] = []
        for change in try changes(repo) {
            let file = try ownerFile(change.path, in: source)
            guard (try? FileManager.default.attributesOfItem(atPath: file.path)) != nil else { continue }
            try fileOps.copy(file, to: attempt.appending(path: "files/\(change.path)"))
            if change.action == .delete {
                let copy = attempt.appending(path: "removed/\(change.path)")
                try fileOps.copy(file, to: copy)
                removed.append(copy)
            }
        }
        return removed
    }

    /// The owner's newer commits, merged into HQ's goal branch in HQ's own clone. A conflict leaves both as they were.
    /// The returned repo starts from the owner's newest commit, so the Report still shows only what HQ changed.
    public func bringInOwnersCommits(_ repo: GoalRepo) throws -> (repo: GoalRepo, conflicts: [String]) {
        let check = try preflight(repo)
        guard let branch = check.branch else { throw HQGitError.preflightRefused(check.problems) }
        guard check.behind > 0 else { return (repo, []) }
        return try attempt {
            let newest = try git.run(["rev-parse", "refs/hq/owner/\(branch)"], in: repo.repo).output
            var after = repo
            // Their new commits may hold new secrets: left out before the merge writes anything.
            (after.leftOut, after.leftOutCount) = try leaveOut(in: repo.repo, commits: [repo.baseCommit, newest])
            let outcome = try merge(
                newest, message: "Bring in the owner's newer commits", in: repo.goalWorktree, owner: false)
            if case .conflicts(let files) = outcome { return (repo, files) }
            after.baseCommit = newest
            return (after, [])
        }
    }
}

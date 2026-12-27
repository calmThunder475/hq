import Foundation
import HQModel

/// HQ commits each task's changes itself (trial-run finding 4). A task worktree's `.git` file points into the
/// repo's `.git/worktrees/<task>`, outside the employee's sandbox, so employees never run `git commit`; HQ does,
/// after the run, with the task's message and the employee as author. The sandbox stays as it is.
extension HQGit {
    /// Files HQ never lets into a commit: coverage data a debug build's children write (finding 5) and Finder's.
    public static let excluded = ["*.profraw", ".DS_Store"]

    /// Adds `excluded` to the repo's `info/exclude`, shared by all its worktrees. Safe to repeat.
    public func writeExcludes(_ repo: GoalRepo) throws {
        try guardian.require(repo.repo)
        let common = try attempt { try git.run(["rev-parse", "--git-common-dir"], in: repo.repo).output }
        let base = common.hasPrefix("/") ? URL(filePath: common) : repo.repo.appending(path: common)
        let file = base.appending(path: "info/exclude")
        try guardian.require(file)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        for pattern in Self.excluded where !text.split(separator: "\n").contains(Substring(pattern)) {
            if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
            text += pattern + "\n"
        }
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    /// Commits everything the run left in the task's worktree (excludes respected). Nil when nothing changed.
    @discardableResult
    public func commitTask(_ worktree: URL, message: String, author: String) throws -> String? {
        try guardian.require(worktree)
        return try attempt {
            try git.run(["add", "-A"], in: worktree)
            let staged = try git.run(["diff", "--cached", "--quiet"], in: worktree, allowFailure: true)
            guard staged.status != 0 else { return nil }
            try git.run(["commit", "-q", "--no-verify", "--author", author, "-m", message], in: worktree)
            return try git.run(["rev-parse", "HEAD"], in: worktree).output
        }
    }

    /// The task's own commits that the goal branch doesn't have; merges (catching up) don't count.
    public func commitsAhead(_ repo: GoalRepo, task: String) throws -> Int {
        try attempt {
            Int(
                try git.run(
                    ["rev-list", "--count", "--no-merges", "\(repo.goalBranch)..\(repo.taskBranch(task))"],
                    in: repo.repo
                )
                .output) ?? 0
        }
    }

    /// True when the worktree has no uncommitted change HQ would commit.
    public func isClean(_ worktree: URL) throws -> Bool {
        try guardian.require(worktree)
        return try attempt { try git.run(["status", "--porcelain"], in: worktree).output.isEmpty }
    }

    /// Brings the goal branch's newer commits (finished dependencies) into a task branch made earlier, so a
    /// dependent task always starts with its dependencies' files (finding 1). A conflict leaves the branch as it
    /// was and lists the files.
    public func catchUp(_ repo: GoalRepo, task: String, worktree: URL) throws -> MergeOutcome {
        try guardian.require(worktree)
        return try attempt {
            let behind = try git.run(
                ["rev-list", "--count", "\(repo.taskBranch(task))..\(repo.goalBranch)"], in: repo.repo
            ).output
            guard behind != "0" else {
                return .merged(commit: try git.run(["rev-parse", "HEAD"], in: worktree).output)
            }
            return try merge(
                repo.goalBranch, message: "Bring in the goal branch", in: worktree, owner: false, fastForward: true)
        }
    }

    /// "Backend developer (HQ) <backend-developer@hq.invalid>": the employee as the commit's author.
    public static func author(role: String) -> String {
        let safe = role.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let words = safe.split(separator: "-").map(String.init)
        let name = words.enumerated().map { index, word in
            ["ceo", "qa", "ui", "ux"].contains(word)
                ? word.uppercased()
                : index == 0 ? word.prefix(1).uppercased() + word.dropFirst() : word
        }.joined(separator: " ")
        return "\(name.isEmpty ? "Employee" : name) (HQ) <\(safe.isEmpty ? "employee" : safe)@hq.invalid>"
    }
}

import Foundation

/// What a task has changed so far, for its employee's inspector and Watch. Read only: no lock is taken, so nothing
/// gets in the way of the work.
extension HQGit {
    private static let reading = ["--no-optional-locks", "-c", "core.quotePath=false"]

    /// The files a task's worktree differs in from where it left the goal branch, commits and unsaved work alike.
    public func liveChanges(_ repo: GoalRepo, worktree: URL) throws -> [FileStat] {
        try guardian.require(worktree)
        return try attempt {
            let base = try git.run(Self.reading + ["merge-base", repo.goalBranch, "HEAD"], in: worktree).output
            let changed = try git.run(Self.reading + ["diff", "--numstat", "--no-renames", base], in: worktree).lines
            let new = try git.run(Self.reading + ["ls-files", "--others", "--exclude-standard"], in: worktree).lines
            return changed.compactMap(FileStat.init(numstat:)) + new.map { FileStat(path: $0, removed: 0) }
        }
    }
}

extension FileStat {
    /// Not in git yet: nothing removed, and its lines aren't counted. A changed binary file has neither number.
    public var isNew: Bool { added == nil && removed == 0 }

    /// A line of `git diff --numstat`.
    init?(numstat line: String) {
        let fields = line.split(separator: "\t", maxSplits: 2).map(String.init)
        guard fields.count == 3 else { return nil }
        self.init(path: fields[2], added: Int(fields[0]), removed: Int(fields[1]))
    }
}

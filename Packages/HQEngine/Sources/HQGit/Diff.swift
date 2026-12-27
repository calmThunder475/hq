import Foundation

/// One line of a file's changes.
public struct DiffLine: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable { case same, added, removed, gap }
    public var id: Int
    public var kind: Kind
    /// Its number in the new file; in the old one for a removed line.
    public var number: Int?
    public var text: String

    public init(id: Int, kind: Kind, number: Int?, text: String) {
        (self.id, self.kind, self.number, self.text) = (id, kind, number, text)
    }

    public static let most = 3000

    /// The hunks of one file's unified diff.
    static func parse(_ diff: String) -> [DiffLine] {
        var lines: [DiffLine] = [], old = 0, new = 0, inHunk = false
        for raw in diff.split(separator: "\n", omittingEmptySubsequences: false) where lines.count < most {
            if raw.hasPrefix("@@") {
                let starts = raw.split(separator: " ").dropFirst().prefix(2).map {
                    Int($0.dropFirst().split(separator: ",")[0]) ?? 0
                }
                guard starts.count == 2 else { continue }
                if inHunk { lines.append(DiffLine(id: lines.count, kind: .gap, number: nil, text: "")) }
                (old, new, inHunk) = (starts[0], starts[1], true)
                continue
            }
            guard inHunk, let mark = raw.first else { continue }
            let text = String(raw.dropFirst())
            switch mark {
            case "+":
                lines.append(DiffLine(id: lines.count, kind: .added, number: new, text: text))
                new += 1
            case "-":
                lines.append(DiffLine(id: lines.count, kind: .removed, number: old, text: text))
                old += 1
            case " ":
                lines.append(DiffLine(id: lines.count, kind: .same, number: new, text: text))
                (old, new) = (old + 1, new + 1)
            default: break
            }
        }
        return lines
    }

    /// A new file: every line is added.
    public static func new(_ text: String) -> [DiffLine] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.prefix(most).enumerated().map {
            DiffLine(id: $0.offset, kind: .added, number: $0.offset + 1, text: $0.element)
        }
    }
}

/// A commit HQ made of a task's work, for Replay.
public struct TaskCommit: Sendable, Equatable, Identifiable {
    public var id: String
    public var date: Date
    public var files: [FileStat]
}

extension HQGit {
    /// No external diff tool or text filter that a repo's own files could name ever runs.
    private static let diffing = ["-U4", "--no-color", "--no-ext-diff", "--no-textconv", "--no-renames"]

    /// What a worktree's file has changed since the task began.
    public func liveDiff(_ repo: GoalRepo, worktree: URL, file: String) throws -> [DiffLine] {
        try guardian.require(worktree)
        return try attempt {
            let base = try git.run(["merge-base", repo.goalBranch, "HEAD"], in: worktree).output
            return DiffLine.parse(try git.run(["diff"] + Self.diffing + [base, "--", file], in: worktree).stdout)
        }
    }

    // MARK: Replay

    /// The task's own commits, oldest first, from the goal's repo or, once that is gone, from its bundle.
    public func commits(_ repo: GoalRepo, task: String) throws -> [TaskCommit] {
        guard let place = try objects(of: repo) else { return [] }
        return try attempt {
            let range = "\(repo.baseCommit)..\(repo.taskBranch(task))"
            let log = try git.run(
                ["log", "--reverse", "--no-merges", "--format=%H %ct %s", range], in: place, allowFailure: true)
            guard log.status == 0 else { return [] }
            return try log.lines.compactMap { line in
                let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
                // Dependencies' commits are on the branch too.
                guard parts.count == 3, parts[2].hasPrefix("\(task): "), let time = Double(parts[1]) else { return nil }
                let files = try git.run(["show", "--numstat", "--no-renames", "--format=", parts[0]], in: place).lines
                return TaskCommit(
                    id: parts[0], date: Date(timeIntervalSince1970: time),
                    files: files.compactMap(FileStat.init(numstat:)))
            }
        }
    }

    public func diff(_ repo: GoalRepo, commit: String, file: String) throws -> [DiffLine] {
        guard let place = try objects(of: repo), commit.allSatisfy(\.isHexDigit) else { return [] }
        return try attempt {
            DiffLine.parse(
                try git.run(["show", "--format="] + Self.diffing + [commit, "--", file], in: place).stdout)
        }
    }

    /// Where the goal's git objects can be read. A bundle is unpacked once, beside the bundles.
    private func objects(of repo: GoalRepo) throws -> URL? {
        let files = FileManager.default
        if files.fileExists(atPath: repo.repo.appending(path: ".git").path) { return repo.repo }
        let bundle = paths.history.appending(path: "\(repo.goal).bundle")
        guard files.fileExists(atPath: bundle.path) else { return nil }
        let unpacked = paths.history.appending(path: "unpacked/\(repo.goal).git", directoryHint: .isDirectory)
        try guardian.require(unpacked)
        if files.fileExists(atPath: unpacked.appending(path: "HEAD").path) { return unpacked }
        try files.createDirectory(at: unpacked.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try attempt {
            try git.run(["clone", "--mirror", "-q", bundle.path, unpacked.path])
            return unpacked
        }
    }
}

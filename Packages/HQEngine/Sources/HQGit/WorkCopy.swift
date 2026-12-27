import Foundation

/// The owner takes a merged goal's work out of HQ's copy (trial finding 27e). It only ever adds one new folder.
extension HQGit {
    /// The files on `main` of a goal with no workspace. Links and submodules stay behind.
    public func workFiles(_ repo: GoalRepo) throws -> [String] {
        guard repo.kind == .none else { throw HQGitError.wrongKind(expected: .none, actual: repo.kind) }
        return try attempt {
            try git.run(["-c", "core.quotePath=false", "ls-tree", "-r", "HEAD"], in: repo.repo).lines.compactMap {
                let parts = $0.split(separator: "\t", maxSplits: 1)
                guard parts.count == 2, parts[0].hasPrefix("100") else { return nil }
                return String(parts[1])
            }
        }
    }

    /// Copies them into a new folder `name` inside `folder`, which the owner chose. Refuses when it is there already, and
    /// leaves nothing behind when it can't finish.
    public func copyWork(_ repo: GoalRepo, into folder: URL, as name: String) throws -> URL {
        try policy.check(folder, paths: paths)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else { throw HQGitError.invalidName(name) }
        let files = try workFiles(repo), manager = FileManager.default
        let goal = folder.appending(path: name, directoryHint: .isDirectory)
        guard !manager.fileExists(atPath: goal.path) else { throw HQGitError.alreadyExists(goal.path) }
        let part = folder.appending(path: ".hq-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try manager.createDirectory(at: part, withIntermediateDirectories: false)
            for file in files {
                let target = part.appending(path: file)
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: repo.repo.appending(path: file), to: target)
            }
            try manager.moveItem(at: part, to: goal)
        } catch {
            try? manager.removeItem(at: part)
            throw error
        }
        return goal
    }
}

extension HQGit {
    /// A goal that builds on another starts from that goal's merged `main`, in a repo of its own (trial finding 28).
    func cloneWorkRepo(goal: String, from base: GoalRepo) throws -> (URL, String) {
        guard base.kind == .none else { throw HQGitError.wrongKind(expected: .none, actual: base.kind) }
        let repo = paths.work.appending(path: goal)
        try guardian.require(base.repo)
        try guardian.require(repo)
        guard !FileManager.default.fileExists(atPath: repo.path) else { throw HQGitError.alreadyExists(repo.path) }
        try FileManager.default.createDirectory(at: paths.work, withIntermediateDirectories: true)
        try git.run(
            [
                "clone", "-q", "--no-hardlinks", "--single-branch", "--no-tags", "--branch", "main",
                "--template=\(paths.emptyHooks.path)",
            ] + git.hqConfig.flatMap { ["-c", $0] } + [base.repo.path, repo.path])
        try git.run(["remote", "remove", "origin"], in: repo)
        return (repo, try git.run(["rev-parse", "HEAD"], in: repo).output)
    }
}

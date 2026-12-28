import Foundation
import HQModel

/// Keeping secrets, build folders and big files out of HQ's copy of a project (owner change 23). A file that isn't
/// there can't be read, whatever an employee runs. In a git project they stay in the commits, so a merge never takes
/// them away; they are only never written out.
extension HQGit {
    /// Refuses a folder the owner didn't add, and any change to one that is Read only.
    func requireAccess(_ source: URL, toChange: Bool = false) throws {
        guard let access, !guardian.isInside(source) else { return }
        guard let allowed = try access(source) else { throw HQGitError.notGranted(source.path) }
        if toChange, allowed != .work { throw HQGitError.readOnly(source.path) }
    }

    /// HQ quit while it copied a project: the half copy goes to the Trash, and the copy is made afresh.
    public func clearLeftover(goal: String) throws {
        try Self.validate(goal)
        for folder in [paths.repos.appending(path: goal), paths.worktrees.appending(path: goal)]
        where FileManager.default.fileExists(atPath: folder.path) {
            try guardian.require(folder)
            try trash.trash(folder)
        }
    }

    /// The project's own secret patterns, from the `.gitignore` at its top.
    public static func patterns(of folder: URL) -> LeftOut {
        LeftOut(gitignore: (try? String(contentsOf: folder.appending(path: ".gitignore"), encoding: .utf8)) ?? "")
    }

    func leftOut(inFolder source: URL) throws -> (LeftOut, Int) {
        (Self.patterns(of: source), try walk(source).leftOut)
    }

    /// Sets which tracked files are never written out in this clone and its worktrees, and says how many there are.
    func leaveOut(in repo: URL, commits: [String]) throws -> (LeftOut, Int) {
        var patterns = LeftOut()
        var files: Set<String> = []
        for commit in commits {
            let ignore = try git.run(["show", "\(commit):.gitignore"], in: repo, allowFailure: true)
            if ignore.status == 0 {
                let own = LeftOut(gitignore: ignore.stdout).ownPatterns
                patterns.ownPatterns += own.filter { !patterns.ownPatterns.contains($0) }
            }
        }
        for commit in commits {
            for (path, bytes) in try tree(commit, in: repo) where patterns.why(path, bytes: bytes) != nil {
                files.insert(path)
            }
        }
        try git.run(["config", "core.sparseCheckout", "true"], in: repo)
        try git.run(["config", "core.sparseCheckoutCone", "false"], in: repo)
        // A file an employee makes at one of these paths never becomes a commit either.
        try git.run(["config", "sparse.expectFilesOutsideOfPatterns", "true"], in: repo)
        let text = (["/*"] + files.sorted().map(Self.sparseLine)).joined(separator: "\n") + "\n"
        for folder in try sparseFolders(repo) {
            let file = folder.appending(path: "info/sparse-checkout")
            try guardian.require(file)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        return (patterns, files.count)
    }

    /// The clone's own git folder and each worktree's.
    private func sparseFolders(_ repo: URL) throws -> [URL] {
        let common = repo.appending(path: ".git")
        let worktrees = common.appending(path: "worktrees")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: worktrees.path)) ?? []
        return [common] + names.map { worktrees.appending(path: $0) }
    }

    /// `!/path`, with the characters a pattern would read as its own escaped.
    static func sparseLine(_ path: String) -> String {
        var line = "!/"
        for character in path {
            if "\\*?[] #!".contains(character) { line += "\\" }
            // A pattern is one line; a name with a line break in it is matched by any character there.
            line += character.isNewline ? "?" : String(character)
        }
        return line
    }

    /// Every file of a commit with its size.
    func tree(_ commit: String, in repo: URL) throws -> [(String, Int64)] {
        try git.run(["ls-tree", "-r", "-l", "-z", "--full-tree", commit], in: repo).stdout.split(separator: "\0")
            .compactMap(Self.treeLine)
    }

    // MARK: One file the owner allowed

    /// Puts one left-out file into one task's worktree, after the owner's yes for that file and that task.
    public func placeAllowed(_ path: String, _ repo: GoalRepo, in worktree: URL) throws -> Bool {
        try guardian.require(worktree)
        let target = try Self.inside(worktree, path)
        let manager = FileManager.default
        try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let source = repo.source {
            try requireAccess(source)
            let file = try ownerFile(path, in: source)
            // A link could lead anywhere, so only a real file inside the project is copied.
            let real = PathGuard.resolved(file)
            guard real.hasPrefix(PathGuard.resolved(source) + "/") else { throw HQGitError.outsideHQ(path) }
            if (try? manager.attributesOfItem(atPath: file.path)[.type]) as? FileAttributeType == .typeRegular {
                try SystemFileOps().copy(file, to: target)
                return true
            }
        }
        return false
    }

    /// `path` in the worktree, by its parts: comparing standardized paths fails under /private/tmp, where a file that
    /// isn't there yet keeps the /private and its folder loses it.
    private static func inside(_ worktree: URL, _ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !path.isEmpty, !parts.contains(where: { ["", ".", "..", ".git"].contains($0.lowercased()) }) else {
            throw HQGitError.outsideHQ(path)
        }
        return worktree.appending(path: path)
    }

    /// Takes HQ's copy of an allowed file away again, before anything is committed.
    public func removeAllowed(_ path: String, from worktree: URL) throws {
        let target = try Self.inside(worktree, path)
        try guardian.require(target)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }
}

import Foundation
import HQModel

/// Moves a folder to the Trash. Tests use a folder of their own instead of the owner's Trash.
public protocol Trash: Sendable {
    func trash(_ url: URL) throws
}

public struct SystemTrash: Trash {
    public init() {}

    public func trash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

/// Says whether a process holds a file open.
public protocol LockProbe: Sendable {
    func isHeld(_ url: URL) -> Bool
}

/// `lsof -t <file>` exits 0 when some process has the file open.
public struct LsofLockProbe: LockProbe {
    public init() {}

    public func isHeld(_ url: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/lsof")
        process.arguments = ["-t", url.path]
        process.environment = ChildEnvironment.inherited
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // If lsof can't run, assume the lock is held: leaving a stale lock is safer than removing a live one.
        guard (try? process.run()) != nil else { return true }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}

/// One step of retiring a goal, logged before anything runs (the dry run).
public enum GuardAction: Sendable, Equatable, CustomStringConvertible {
    case writeBundle(URL)
    case trash(URL)
    case pruneWorktrees(URL)

    public var description: String {
        switch self {
        case .writeBundle(let url): "write git bundle \(url.path)"
        case .trash(let url): "move to Trash \(url.path)"
        case .pruneWorktrees(let url): "prune worktree records in \(url.path)"
        }
    }

    var target: URL {
        switch self {
        case .writeBundle(let url), .trash(let url), .pruneWorktrees(let url): url
        }
    }
}

extension HQGit {
    /// The steps that retire a goal after Merge or Discard: its history is bundled to `~/HQ/history/`, then its
    /// worktrees and HQ-owned repo go to the Trash. A goal with no workspace keeps `~/HQ/work/<goal>` in place.
    public func retirePlan(_ repo: GoalRepo) -> [GuardAction] {
        var bundle = paths.history.appending(path: "\(repo.goal).bundle")
        var suffix = 2
        while FileManager.default.fileExists(atPath: bundle.path) {
            bundle = paths.history.appending(path: "\(repo.goal)-\(suffix).bundle")
            suffix += 1
        }
        var actions: [GuardAction] = [.writeBundle(bundle)]
        let worktrees = paths.worktrees.appending(path: repo.goal)
        if FileManager.default.fileExists(atPath: worktrees.path) { actions.append(.trash(worktrees)) }
        switch repo.kind {
        case .git: actions.append(.trash(repo.repo))
        case .folder: actions.append(.trash(repo.repo.deletingLastPathComponent()))
        case .none: actions.append(.pruneWorktrees(repo.repo))
        }
        return actions
    }

    /// Checks every step against HQ's roots, logs them all, then runs them. Nothing runs if any step is outside.
    @discardableResult
    public func retire(_ repo: GoalRepo, log: (GuardAction) -> Void) throws -> [GuardAction] {
        let actions = retirePlan(repo)
        for action in actions { try guardian.require(action.target) }
        try guardian.require(repo.repo)
        actions.forEach(log)
        try attempt {
            for action in actions {
                switch action {
                case .writeBundle(let url):
                    try FileManager.default.createDirectory(at: paths.history, withIntermediateDirectories: true)
                    try git.run(["bundle", "create", "-q", url.path, "--all"], in: repo.repo)
                case .trash(let url): try trash.trash(url)
                case .pruneWorktrees(let url): try git.run(["worktree", "prune"], in: url)
                }
            }
        }
        return actions
    }

    /// Removes a stale `index.lock` in an HQ worktree, only when no process holds it. Returns true if removed.
    public func recoverIndexLock(in worktree: URL) throws -> Bool {
        try guardian.require(worktree)
        let path = try attempt { try git.run(["rev-parse", "--git-path", "index.lock"], in: worktree).output }
        let lock = path.hasPrefix("/") ? URL(filePath: path) : worktree.appending(path: path)
        try guardian.require(lock)
        guard FileManager.default.fileExists(atPath: lock.path), !lockProbe.isHeld(lock) else { return false }
        try FileManager.default.removeItem(at: lock)
        return true
    }
}

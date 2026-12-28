import Foundation
import HQModel

/// Everything HQGit refuses, each with the reason its card shows.
public enum HQGitError: Error, Equatable, Sendable, CustomStringConvertible {
    case git(GitFailure)
    /// A path HQ was about to change is outside its two roots; nothing was changed.
    case outsideHQ(String)
    /// Eval or live-test mode is on and the workspace is outside `~/HQ/` (plan, M4; T8).
    case workspaceRefused(String)
    case invalidName(String)
    case notAGitRepo(String)
    case emptyRepo(String)
    case alreadyExists(String)
    case preflightRefused([PreflightProblem])
    case wrongKind(expected: WorkspaceKind, actual: WorkspaceKind)
    case copyLimit(String)
    /// A copy-back attempt is unreconciled; restore it from backup (or finish it) before retrying.
    case copyBackNeedsReconcile(String)
    /// The owner hasn't added this folder in Projects, or took it away (owner change 23).
    case notGranted(String)
    /// The folder is Read only: nothing is brought back into it.
    case readOnly(String)
    /// The owner's branch moved on since the goal started; HQ brings that in on its side first.
    case behind(Int)
    /// The owner's repo already has another branch with this goal's name.
    case branchExists(String)

    public var description: String {
        switch self {
        case .git(let failure): failure.description
        case .outsideHQ(let path): "HQ-GIT-010: refused to change \(path): it is outside HQ's folders"
        case .workspaceRefused(let path):
            "HQ-GIT-011: eval and live-test goals may only use folders inside ~/HQ/, not \(path)"
        case .invalidName(let name): "HQ-GIT-012: \"\(name)\" isn't a valid goal or task id"
        case .notAGitRepo(let path): "HQ-GIT-013: \(path) is not a git repository"
        case .emptyRepo(let path): "HQ-GIT-014: \(path) has no commits yet"
        case .alreadyExists(let path): "HQ-GIT-015: \(path) already exists"
        case .preflightRefused(let problems):
            "HQ-GIT-016: merge refused: " + problems.map(\.description).joined(separator: "; ")
        case .wrongKind(let expected, let actual):
            "HQ-GIT-017: this needs a \(expected.rawValue) workspace, not \(actual.rawValue)"
        case .copyLimit(let reason): "HQ-GIT-018: the folder is too big to copy: \(reason)"
        case .copyBackNeedsReconcile(let attempt):
            "HQ-GIT-019: copy-back \(attempt) stopped partway; restore it from backup before retrying"
        case .notGranted(let path): "HQ-GIT-020: \(path) isn't one of your projects in HQ; add it in Projects first"
        case .readOnly(let path): "HQ-GIT-021: \(path) is Read only; change its access in Projects before you merge"
        case .behind(let commits):
            "HQ-GIT-022: your branch has \(commits) new \(commits == 1 ? "commit" : "commits"); bring them in first"
        case .branchExists(let branch): "HQ-GIT-023: your project already has another branch named \(branch)"
        }
    }
}

/// Which folders a goal may use. In eval or live-test mode every workspace must be inside HQ's roots.
public struct WorkspacePolicy: Sendable, Equatable {
    public var evalMode: Bool

    public init(evalMode: Bool = false) { self.evalMode = evalMode }

    /// The variables that put HQ in eval mode: the eval runner's and the live tests'. While either is set, no goal
    /// can use a folder outside HQ's roots (🛑 gate 3 comes before the first run in the owner's own folders).
    public static let evalVariables = ["HQ_EVAL", "HQ_LIVE_CLAUDE"]

    public init(environment: [String: String]) {
        evalMode = Self.evalVariables.contains { !(environment[$0] ?? "").isEmpty && environment[$0] != "0" }
    }

    public func check(_ workspace: URL, paths: HQPaths) throws {
        if evalMode, !PathGuard(paths: paths).isInside(workspace) {
            throw HQGitError.workspaceRefused(workspace.path)
        }
    }
}

/// Resolves symlinks before comparing, so `/var` and `/private/var` (or a planted link) can't fool the check.
public struct PathGuard: Sendable {
    public let paths: HQPaths

    public init(paths: HQPaths) { self.paths = paths }

    public func isInside(_ url: URL) -> Bool {
        let target = Self.resolved(url)
        return [paths.dataRoot, paths.workRoot].map(Self.resolved).contains {
            target == $0 || target.hasPrefix($0 + "/")
        }
    }

    public func require(_ url: URL) throws {
        guard isInside(url) else { throw HQGitError.outsideHQ(url.path) }
    }

    /// The path with symlinks resolved; a missing tail is resolved through its nearest existing parent.
    static func resolved(_ url: URL) -> String {
        var existing = url.standardizedFileURL
        var tail: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.path != "/" {
            tail.insert(existing.lastPathComponent, at: 0)
            existing = existing.deletingLastPathComponent()
        }
        let base = existing.resolvingSymlinksInPath().path
        return ([base == "/" ? "" : base] + tail).joined(separator: "/")
    }
}

/// A goal's repo: the HQ-owned clone, the scratch copy, or the fresh work repo.
public struct GoalRepo: Sendable, Equatable, Codable {
    public var goal: String
    public var kind: WorkspaceKind
    /// The repo HQ works in. For `.git` an HQ clone in `~/HQ/repos/`, for `.folder` `~/HQ/repos/<goal>/repo`,
    /// for `.none` `~/HQ/work/<goal>`.
    public var repo: URL
    /// The owner's repo or folder; nil for `.none`.
    public var source: URL?
    /// The owner's commit (or the copy's commit) the goal started from.
    public var baseCommit: String
    /// The worktree on the goal branch, where task branches are merged.
    public var goalWorktree: URL
    /// The project's own secret patterns, and how many of its files HQ left out of the copy (owner change 23).
    public var leftOut: LeftOut?
    public var leftOutCount: Int?
    /// The owner's folder as it was when HQ copied it (`HQGit.fingerprint`).
    public var fingerprint: String?

    public var goalBranch: String { Self.goalBranch(goal) }
    public static func goalBranch(_ goal: String) -> String { "hq/\(goal)/main" }
    public func taskBranch(_ task: String) -> String { "hq/\(goal)/\(task)" }
}

/// The outcome of merging one branch into another.
public enum MergeOutcome: Sendable, Equatable {
    case merged(commit: String)
    /// The merge was aborted; these files conflicted.
    case conflicts([String])
}

/// One file in a diff, for the Report.
public struct FileStat: Sendable, Equatable, Codable {
    public var path: String
    /// nil for binary files.
    public var added: Int?
    public var removed: Int?

    public init(path: String, added: Int? = nil, removed: Int? = nil) {
        (self.path, self.added, self.removed) = (path, added, removed)
    }
}

/// Git work for goals: repos, worktrees, merges, retiring and the non-git copy-back.
public struct HQGit: Sendable {
    public let paths: HQPaths
    public let git: Git
    public var policy: WorkspacePolicy
    public var copyLimits = CopyLimits.standard
    /// What the owner allows in a folder of theirs, or nil when they never added it. The office always sets it.
    public var access: (@Sendable (URL) throws -> ProjectAccess?)?
    let trash: any Trash
    let lockProbe: any LockProbe
    let fileOps: any FileOps

    public init(
        paths: HQPaths, redactor: Redactor, policy: WorkspacePolicy = WorkspacePolicy(),
        trash: any Trash = SystemTrash(), lockProbe: any LockProbe = LsofLockProbe(),
        fileOps: any FileOps = SystemFileOps()
    ) {
        self.paths = paths
        git = Git(redactor: redactor, emptyHooks: paths.emptyHooks)
        self.policy = policy
        self.trash = trash
        self.lockProbe = lockProbe
        self.fileOps = fileOps
    }

    var guardian: PathGuard { PathGuard(paths: paths) }

    static func validate(_ name: String) throws {
        guard name.range(of: "^[a-z0-9][a-z0-9-]{0,47}$", options: .regularExpression) != nil else {
            throw HQGitError.invalidName(name)
        }
    }

    /// Wraps git failures so callers handle one error type.
    @discardableResult
    func attempt<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch let failure as GitFailure { throw HQGitError.git(failure) }
    }

    // MARK: Goals

    /// Prepares the goal's repo and its goal worktree. Nothing in the owner's repo or folder is written.
    /// `workRepo` places a `.none` goal's work repo somewhere else inside HQ's roots (the demo goal's
    /// `$HQ_WORK_ROOT/demo`); it defaults to `work/<goal>`.
    /// `base` is a merged goal with no workspace, whose files a `.none` goal starts from.
    public func prepare(
        goal: String, kind: WorkspaceKind, source: URL? = nil, workRepo: URL? = nil, base: GoalRepo? = nil
    ) throws -> GoalRepo {
        try Self.validate(goal)
        if let source {
            try policy.check(source, paths: paths)
            try requireAccess(source)
        }
        try FileManager.default.createDirectory(at: paths.emptyHooks, withIntermediateDirectories: true)
        return try attempt {
            let (repo, base) =
                switch kind {
                case .git: try cloneOwnerRepo(goal: goal, source: source)
                case .folder: try copyOwnerFolder(goal: goal, source: source)
                case .none:
                    if let base {
                        try cloneWorkRepo(goal: goal, from: base)
                    } else {
                        try startWorkRepo(goal: goal, at: workRepo)
                    }
                }
            let branch = "hq/\(goal)/main"
            try git.run(["branch", branch, base], in: repo)
            // Before any file is written out: what is left out never reaches HQ's folders as a file.
            var patterns: LeftOut?
            var count: Int?
            if kind == .git { (patterns, count) = try leaveOut(in: repo, commits: [base]) }
            if kind == .folder, let source { (patterns, count) = try leftOut(inFolder: source) }
            let goalWorktree = paths.worktrees.appending(path: goal).appending(path: "_goal")
            try guardian.require(goalWorktree)
            try git.run(["worktree", "add", goalWorktree.path, branch], in: repo)
            var made = GoalRepo(
                goal: goal, kind: kind, repo: repo, source: source, baseCommit: base, goalWorktree: goalWorktree)
            (made.leftOut, made.leftOutCount) = (patterns, count)
            made.fingerprint = kind == .git ? base : kind == .folder ? try source.map(files(fingerprint:)) : nil
            return made
        }
    }

    /// The push URL of every HQ clone's `origin`: no remote helper exists for it, so `git push` fails.
    public static let noPushURL = "hq-never-pushes://the-owner-merges-in-the-inbox"

    func cloneOwnerRepo(goal: String, source: URL?) throws -> (URL, String) {
        guard let source else { throw HQGitError.notAGitRepo("(none)") }
        let topLevel = try git.runInOwnerRepo(["rev-parse", "--show-toplevel"], in: source, allowFailure: true)
        guard topLevel.status == 0 else { throw HQGitError.notAGitRepo(source.path) }
        let head = try git.runInOwnerRepo(["rev-parse", "--verify", "--quiet", "HEAD"], in: source, allowFailure: true)
        guard head.status == 0 else { throw HQGitError.emptyRepo(source.path) }
        let clone = paths.repos.appending(path: goal)
        try guardian.require(clone)
        guard !FileManager.default.fileExists(atPath: clone.path) else { throw HQGitError.alreadyExists(clone.path) }
        try FileManager.default.createDirectory(at: paths.repos, withIntermediateDirectories: true)
        // --no-hardlinks: the clone shares no object files with the owner's .git. The empty template and
        // core.hooksPath mean none of the owner's hooks are copied or run.
        let config = git.hqConfig.flatMap { ["-c", $0] }
        try git.run(
            ["clone", "--no-hardlinks", "--no-checkout", "--template=\(paths.emptyHooks.path)"] + config
                + [topLevel.output, clone.path])
        // Fetching from the owner's repo still works (OwnerMerge reads it); pushing to it can't.
        try git.run(["config", "remote.origin.pushurl", Self.noPushURL], in: clone)
        return (clone, try git.run(["rev-parse", "HEAD"], in: clone).output)
    }

    func startWorkRepo(goal: String, at location: URL? = nil) throws -> (URL, String) {
        let repo = location ?? paths.work.appending(path: goal)
        try guardian.require(repo)
        guard !FileManager.default.fileExists(atPath: repo.path) else { throw HQGitError.alreadyExists(repo.path) }
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try initRepo(repo)
        try git.run(["commit", "--allow-empty", "-q", "-m", "Start of goal \(goal)"], in: repo)
        return (repo, try git.run(["rev-parse", "HEAD"], in: repo).output)
    }

    func initRepo(_ repo: URL) throws {
        try git.run(["init", "-q", "-b", "main", "--template=\(paths.emptyHooks.path)"], in: repo)
        for setting in git.hqConfig {
            let parts = setting.split(separator: "=", maxSplits: 1).map(String.init)
            try git.run(["config", parts[0], parts[1]], in: repo)
        }
    }

    // MARK: Tasks

    /// `~/HQ/worktrees/<goal>/<task>` on `hq/<goal>/<task>`, made from the goal branch.
    public func addWorktree(_ repo: GoalRepo, task: String) throws -> URL {
        try Self.validate(task)
        let worktree = paths.worktrees.appending(path: repo.goal).appending(path: task)
        try guardian.require(worktree)
        let branch = repo.taskBranch(task)
        try writeExcludes(repo)
        try attempt {
            // A failed earlier add can leave its branch (and a stale worktree entry) behind: reuse the branch.
            _ = try? git.run(["worktree", "prune"], in: repo.repo)
            let exists = (try? git.run(["rev-parse", "--verify", "-q", "refs/heads/\(branch)"], in: repo.repo)) != nil
            let arguments =
                exists
                ? ["worktree", "add", "-q", worktree.path, branch]
                : ["worktree", "add", "-q", "-b", branch, worktree.path, repo.goalBranch]
            try git.run(arguments, in: repo.repo)
        }
        return worktree
    }

    /// Merges a task branch into the goal branch. On a conflict the merge is aborted and the files are listed.
    public func mergeTask(_ repo: GoalRepo, task: String) throws -> MergeOutcome {
        try attempt {
            try merge(repo.taskBranch(task), message: "Merge task \(task)", in: repo.goalWorktree, owner: false)
        }
    }

    func merge(_ branch: String, message: String, in directory: URL, owner: Bool, fastForward: Bool = false) throws
        -> MergeOutcome
    {
        let arguments = ["merge", fastForward ? "--ff" : "--no-ff", "--no-edit", "-m", message, branch]
        let result =
            owner
            ? try git.runInOwnerRepo(arguments, in: directory, allowFailure: true)
            : try git.run(arguments, in: directory, allowFailure: true)
        let run = { (args: [String]) in
            owner ? try git.runInOwnerRepo(args, in: directory) : try git.run(args, in: directory)
        }
        if result.status == 0 { return .merged(commit: try run(["rev-parse", "HEAD"]).output) }
        let conflicted = try run(["diff", "--name-only", "--diff-filter=U"]).lines
        guard !conflicted.isEmpty else {
            throw GitFailure(
                kind: GitFailure.kind(for: result.stderr), arguments: arguments, exitCode: result.status,
                message: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        _ = try run(["merge", "--abort"])
        return .conflicts(conflicted)
    }

    /// Files the task branch changed since it left the goal branch.
    public func changedFiles(_ repo: GoalRepo, task: String) throws -> [String] {
        try attempt {
            try git.run(
                ["diff", "--name-only", "--no-renames", "\(repo.goalBranch)...\(repo.taskBranch(task))"],
                in: repo.repo
            ).lines
        }
    }

    /// Changed files the task didn't declare in `touches[]`; they go on its review notes.
    public static func undeclared(_ changed: [String], touches: [String]) -> [String] {
        guard !touches.isEmpty else { return [] }
        return changed.filter { file in !touches.contains { Touches.covers($0, file) } }
    }

    /// Per-file line counts of the goal branch against the commit it started from.
    public func diffStats(_ repo: GoalRepo) throws -> [FileStat] {
        try attempt {
            try git.run(["diff", "--numstat", "--no-renames", repo.baseCommit, repo.goalBranch], in: repo.repo).lines
                .compactMap(FileStat.init(numstat:))
        }
    }

    /// For a goal with no workspace, Merge only marks it done: `main` in `~/HQ/work/<goal>` fast-forwards to the
    /// goal branch, and the folder stays in place.
    public func completeWorkGoal(_ repo: GoalRepo) throws {
        guard repo.kind == .none else { throw HQGitError.wrongKind(expected: .none, actual: repo.kind) }
        try guardian.require(repo.repo)
        try attempt { _ = try git.run(["merge", "--ff-only", "-q", repo.goalBranch], in: repo.repo) }
    }
}

/// `touches[]` matching, the same conservative literal-prefix rule as plan serialisation.
public enum Touches {
    /// True when `file` falls under the glob's literal prefix.
    public static func covers(_ glob: String, _ file: String) -> Bool {
        let prefix = PlanValidator.literalPrefix(glob)
        return prefix.isEmpty || file.hasPrefix(prefix) || file == prefix.trimmingCharacters(in: ["/"])
    }
}

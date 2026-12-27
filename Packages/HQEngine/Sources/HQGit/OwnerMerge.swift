import Foundation
import HQModel

/// Why the Merge card refuses.
public enum PreflightProblem: Sendable, Equatable, Codable, CustomStringConvertible {
    case uncommittedChanges([String])
    case operationInProgress(String)
    case detachedHead
    case missingSource(String)

    public var description: String {
        switch self {
        case .uncommittedChanges(let files):
            "Your repo has uncommitted changes in \(files.count) \(files.count == 1 ? "file" : "files")."
        case .operationInProgress(let operation): "A \(operation) is in progress in your repo."
        case .detachedHead: "Your repo isn't on a branch (detached HEAD)."
        case .missingSource(let path): "Your repo is no longer at \(path)."
        }
    }
}

/// What the Merge card shows before the owner approves: the branch, any problems, and how far apart they are.
public struct Preflight: Sendable, Equatable, Codable {
    public var branch: String?
    public var problems: [PreflightProblem]
    /// Goal commits the owner's branch doesn't have.
    public var ahead: Int
    /// Owner commits since the goal started that the goal branch doesn't have.
    public var behind: Int

    public var canMerge: Bool { problems.isEmpty }
}

/// The owner's Inbox approval of one Merge. HQGit writes to the owner's repo or folder only with one.
public struct MergeApproval: Sendable, Equatable {
    public let approvalID: String
    public let goal: String

    public init(approvalID: String, goal: String) {
        self.approvalID = approvalID
        self.goal = goal
    }
}

extension HQGit {
    static let operationMarkers: [(String, String)] = [
        ("merge", "MERGE_HEAD"), ("rebase", "rebase-merge"), ("rebase", "rebase-apply"),
        ("cherry-pick", "CHERRY_PICK_HEAD"), ("revert", "REVERT_HEAD"), ("bisect", "BISECT_LOG"),
    ]

    /// Reads the owner's repo (never writes it) and the HQ clone. Ahead/behind is computed in the clone after
    /// fetching the owner's branch into `refs/hq/owner/`.
    public func preflight(_ repo: GoalRepo) throws -> Preflight {
        guard repo.kind == .git else { throw HQGitError.wrongKind(expected: .git, actual: repo.kind) }
        guard let source = repo.source, FileManager.default.fileExists(atPath: source.path) else {
            return Preflight(
                branch: nil, problems: [.missingSource(repo.source?.path ?? "")], ahead: 0, behind: 0)
        }
        return try attempt {
            var problems: [PreflightProblem] = []
            let dirty = try git.runInOwnerRepo(["status", "--porcelain=v1", "--untracked-files=no"], in: source).lines
                .map { String($0.dropFirst(3)) }
            if !dirty.isEmpty { problems.append(.uncommittedChanges(dirty)) }
            for (operation, marker) in Self.operationMarkers {
                let path = try git.runInOwnerRepo(["rev-parse", "--git-path", marker], in: source).output
                let url = path.hasPrefix("/") ? URL(filePath: path) : source.appending(path: path)
                if FileManager.default.fileExists(atPath: url.path),
                    !problems.contains(.operationInProgress(operation))
                {
                    problems.append(.operationInProgress(operation))
                }
            }
            let head = try git.runInOwnerRepo(
                ["symbolic-ref", "--quiet", "--short", "HEAD"], in: source,
                allowFailure: true)
            guard head.status == 0 else {
                return Preflight(branch: nil, problems: problems + [.detachedHead], ahead: 0, behind: 0)
            }
            let branch = head.output
            try git.run(
                ["fetch", "-q", "--no-tags", "origin", "+refs/heads/\(branch):refs/hq/owner/\(branch)"],
                in: repo.repo)
            let counts = try git.run(
                ["rev-list", "--left-right", "--count", "refs/hq/owner/\(branch)...\(repo.goalBranch)"],
                in: repo.repo
            ).output.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
            return Preflight(
                branch: branch, problems: problems, ahead: counts.count == 2 ? counts[1] : 0,
                behind: counts.first ?? 0)
        }
    }

    /// After the owner's approval: re-runs the preflight, fetches `hq/<goal>/main` into the owner's repo and
    /// merges it into the owner's current branch. A conflict aborts the merge and lists the files.
    public func mergeIntoOwner(_ repo: GoalRepo, approval: MergeApproval) throws -> MergeOutcome {
        guard approval.goal == repo.goal else { throw HQGitError.invalidName(approval.goal) }
        let check = try preflight(repo)
        guard check.canMerge, let source = repo.source else { throw HQGitError.preflightRefused(check.problems) }
        return try attempt {
            try git.runInOwnerRepo(
                ["fetch", "-q", "--no-tags", repo.repo.path, "+\(repo.goalBranch):refs/heads/\(repo.goalBranch)"],
                in: source)
            return try merge(repo.goalBranch, message: "Merge HQ goal \(repo.goal)", in: source, owner: true)
        }
    }
}

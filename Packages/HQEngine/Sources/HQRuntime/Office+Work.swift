import Foundation
import HQGit
import HQModel
import HQOrchestrator
import HQStore

/// A merged goal's work in HQ's copy, and the owner's way to take it out.
public struct FinishedWork: Sendable, Equatable {
    public var folder: URL
    public var files: [String]

    public init(folder: URL, files: [String]) { (self.folder, self.files) = (folder, files) }
}

extension Office {
    public func work(of goal: String) throws -> FinishedWork {
        let repo = try mergedRepo(goal)
        return FinishedWork(folder: repo.repo, files: try git.workFiles(repo))
    }

    /// Where a goal's files can be opened: the finished work, or while its Report waits, the copy it was made in.
    /// Nil when there is none (discarded, or a goal in the owner's repository that is merged).
    public func folder(of goal: String) throws -> URL? {
        guard let record = try store.goal(goal), let repo = try goalRepo(goal) else { return nil }
        let folder: URL? =
            switch record.state {
            // Merged into a project of the owner's: their own folder, as long as it is one of their projects.
            case .merged where repo.kind != .none:
                try repo.source.flatMap { try store.projectAccess($0) == nil ? nil : $0 }
            case .merged: repo.repo
            case .discarded: nil
            default: repo.goalWorktree
            }
        return folder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// The owner chose the folder and pressed the button. No run and no CEO decision calls this.
    @discardableResult
    public func bringWork(of goal: String, into folder: URL) throws -> URL {
        let repo = try mergedRepo(goal), title = try store.goal(goal)?.title ?? goal
        let copy = try git.copyWork(repo, into: folder, as: Self.folderName(title))
        _ = try store.append(
            EventRecord(
                timestamp: store.now(), kind: "goal.brought",
                payload: JSONValue.object(["to": .string(copy.path)]).encodedString, goalId: goal))
        return copy
    }

    /// A goal's title as a folder's name.
    public static func folderName(_ title: String) -> String {
        let plain = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.newlines))
        return plain.isEmpty ? "HQ goal" : String(plain.prefix(80)).trimmingCharacters(in: .whitespaces)
    }

    private func mergedRepo(_ goal: String) throws -> GoalRepo {
        guard let record = try store.goal(goal), record.state == .merged, let json = record.repoJson else {
            throw OrchestratorError.unknownGoal(goal)
        }
        return try JSONDecoder().decode(GoalRepo.self, from: Data(json.utf8))
    }
}

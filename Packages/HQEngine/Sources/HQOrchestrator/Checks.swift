import Foundation
import HQModel

/// Runs a `done_when` command in a task's worktree.
public protocol CommandRunner: Sendable {
    /// nil when commands can't run here; the Report lists them as not checked.
    func run(_ command: String, in directory: URL) async -> (status: Int32, output: String)?
    /// Why HQ won't run this command at all, if it won't; the Report lists it as not checked with this reason.
    func refusal(_ command: String, in directory: URL) -> String?
}

extension CommandRunner {
    public func refusal(_ command: String, in directory: URL) -> String? { nil }
}

/// M2 has no sandbox to run plan commands in, so they wait for M3's sandboxed runner and show as not checked.
public struct DeferredCommands: CommandRunner {
    public init() {}
    public func run(_ command: String, in directory: URL) async -> (status: Int32, output: String)? { nil }
}

/// HQ checks `done_when` itself; the QA verdict alone isn't enough (plan, M2).
struct DoneWhenCheck: Sendable {
    let commands: any CommandRunner

    struct Outcome: Sendable, Equatable {
        var failures: [String] = []
        var unchecked: [String] = []
    }

    /// `documents` is the goal's scratch folder: a `docs/` file may be there instead of in the worktree, since
    /// docs-only roles write there.
    func check(_ items: [DoneWhen], in directory: URL, documents: URL? = nil) async -> Outcome {
        var outcome = Outcome()
        for item in items {
            switch item {
            case .file(let path):
                let inDocuments = documents.map {
                    path.hasPrefix("docs/") && FileManager.default.fileExists(atPath: $0.appending(path: path).path)
                }
                if !FileManager.default.fileExists(atPath: directory.appending(path: path).path), inDocuments != true {
                    outcome.failures.append("\(path) doesn't exist")
                }
            case .command(let command):
                if let reason = commands.refusal(command, in: directory) {
                    outcome.unchecked.append("`\(command)` wasn't run: \(reason)")
                    continue
                }
                guard let result = await commands.run(command, in: directory) else {
                    outcome.unchecked.append("`\(command)` wasn't run (commands run in the sandbox from M3)")
                    continue
                }
                if result.status != 0 {
                    let tail = result.output.split(separator: "\n").suffix(5).joined(separator: "\n")
                    outcome.failures.append("`\(command)` exited \(result.status): \(tail)")
                }
            case .review:
                continue  // the reviewer's verdict covers it
            }
        }
        return outcome
    }
}

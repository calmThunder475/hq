import Foundation
import HQAdapters
import HQGit
import HQModel

/// What a run on Codex that only reads is given. Codex reads files by running commands, and such a run has none, so HQ puts
/// the changes, the files' names and the goal's documents in front of it.
extension RunExecutor {
    static let changesLimit = 60_000, documentLimit = 20_000, documentsLimit = 60_000, filesLimit = 300

    func giveReading(to request: inout RunRequest) throws {
        var parts: [String] = []
        let folder = request.workingDirectory
        let git = HQGit(paths: store.paths, redactor: store.redactor).git
        func ask(_ arguments: [String]) -> String {
            ((try? git.run(arguments, in: folder).output) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) {
            let base = try store.goal(request.goal)?.repoJson.flatMap { json in
                try? Orchestrator.decoder.decode(GoalRepo.self, from: Data(json.utf8)).baseCommit
            }
            var changes = ask(["diff", "--no-ext-diff", "--no-textconv", "\(GoalRepo.goalBranch(request.goal))...HEAD"])
            // A review of the whole goal has nothing of its own yet: what it reads is everything since the start.
            if changes.isEmpty, let base { changes = ask(["diff", "--no-ext-diff", "--no-textconv", base, "HEAD"]) }
            parts.append(
                "### Changes\n\n" + (changes.isEmpty ? "(none)" : Condense.log(changes, limit: Self.changesLimit)))
            let files = ask(["ls-files"]).split(separator: "\n")
            parts.append(
                "### Files\n\n" + files.prefix(Self.filesLimit).joined(separator: "\n")
                    + (files.count > Self.filesLimit ? "\n[… \(files.count - Self.filesLimit) more]" : ""))
        }
        parts += documents(for: request)
        guard !parts.isEmpty else { return }
        let reading = "\n\n## What you read\n\n" + parts.joined(separator: "\n\n")
        request.prompt += reading
        request.resume?.note += reading
    }

    /// The goal's own documents and hand-backs, from HQ's scratch folder; links are left out.
    private func documents(for request: RunRequest) -> [String] {
        guard request.training == nil else { return [] }
        var left = Self.documentsLimit
        return ["docs", "notes"].flatMap { name -> [String] in
            let folder = scratch(for: request).appending(path: name, directoryHint: .isDirectory)
            let files = (try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? []
            return files.sorted().compactMap { file in
                let url = folder.appending(path: file)
                let isFile = try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile
                guard isFile == true, left > 0, let text = try? String(contentsOf: url, encoding: .utf8) else {
                    return nil
                }
                let shown = Condense.log(text, limit: min(Self.documentLimit, left))
                left -= shown.count
                return "### \(name)/\(file)\n\n\(shown)"
            }
        }
    }
}

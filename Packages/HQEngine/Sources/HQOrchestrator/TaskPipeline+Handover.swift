import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// What one task hands the next (trial finding 18): its documents, and its closing notes with their sources. HQ
/// keeps the notes itself, in the goal's `notes/` folder, so findings survive even when a document was never saved.
extension TaskPipeline {
    static let notSaved = "Not saved yet"
    static let emptyKind = "task.empty_handed"

    var scratch: URL { store.paths.scratch.appending(path: goal.id, directoryHint: .isDirectory) }

    /// A role that writes documents but never the branch: its work is in the goal's `docs/` folder.
    func writesDocuments(_ task: PlanTask) -> Bool { config.staff.documentsOnly(Self.role(task, .work)) }

    func noteFile(_ task: String) -> URL { scratch.appending(path: "notes/\(task).md") }

    func keepNotes(_ task: PlanTask, text: String) throws {
        let body = store.redactor.redact(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let file = noteFile(task.id)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try "# Hand-back of \(task.id), \(task.title) (\(task.role))\n\n\(body)\n".write(
            to: file, atomically: true, encoding: .utf8)
    }

    /// A finished task's notes, written from its last run's log when an older HQ didn't keep them.
    func notes(of task: PlanTask) -> URL? {
        let file = noteFile(task.id)
        if FileManager.default.fileExists(atPath: file.path) { return file }
        let last = try? store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task.id && Column("purpose") != "meeting"
                    && Column("log_path") != nil
            ).order(Column("rowid").desc).fetchAll(db)
        }
        for path in (last ?? []).compactMap(\.logPath) {
            guard let text = SessionLog.closingText(URL(filePath: path)) else { continue }
            try? keepNotes(task, text: text)
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
        return nil
    }

    /// The task's own `docs/` files and other declared files that aren't anywhere yet.
    func missingFiles(_ task: PlanTask, worktree: URL) async -> [String] {
        let files = task.doneWhen.filter { if case .file = $0 { true } else { false } }
        return await checks.check(files, in: worktree, documents: scratch).failures
    }

    /// The step for a work run that left nothing behind, or nil when what the task promised is there: a document on
    /// disk (trial finding 18), or for repo work a commit (finding 4).
    func emptyHanded(_ task: PlanTask, text: String, worktree: URL) async throws -> Step? {
        let documents = writesDocuments(task)
        var notes: String?
        if documents || task.phase != .build {
            let missing = await missingFiles(task, worktree: worktree)
            if !missing.isEmpty {
                notes = "\(Self.notSaved): \(missing.joined(separator: "; ")). Save it, then hand back again."
            }
        }
        if task.phase == .build, !documents, try await lane.run({ try git.commitsAhead(repo, task: task.id) }) == 0 {
            notes = Self.noCommit
        }
        guard let notes else { return nil }
        try event(task.id, Self.emptyKind, [:])
        // It says what it's missing: another try, on any model, would end the same way (findings 19 and 23).
        let blocker = Blocker.classify(text)
        if hasCEO, blocker.needsNewPlan {
            let said = Condense.log(store.redactor.redact(text), limit: 1_500)
            return try await blockedByPlan(task, blocker, reason: said, suggestion: nil, worktree: worktree)
        }
        return try await sendBack(task, notes: notes, worktree: worktree)
    }

    /// Where documents go, and what the tasks before this one left, for a run's prompt.
    func handover(_ task: PlanTask, _ purpose: RunPurpose) -> String {
        let docs = scratch.appending(path: "docs").path
        var lines: [String] = []
        let writer = purpose == .work ? writesDocuments(task) : task.phase != .build && canWriteDocuments(task)
        if writer {
            lines.append(
                "Save your documents in \(docs)/ with the Write tool: when this task says `docs/x.md`, the file is "
                    + "`\(docs)/x.md`. Your worktree is read only.")
            if purpose != .work {
                lines.append(
                    "Your verdict is `pass` once your findings are saved, even when they ask for fixes: the next task "
                        + "applies them. Use `fail` only when the goal can't go on without the owner.")
            }
        } else if purpose != .work, writesDocuments(task) {
            lines.append("This task's documents are in \(docs)/: `docs/x.md` means `\(docs)/x.md`.")
        }
        let before = PlanValidator.ancestors(of: task.id, in: plan)
        let given = plan.tasks.filter { before.contains($0.id) }.compactMap { earlier -> String? in
            var parts = earlier.doneWhen.compactMap { item -> String? in
                guard case .file(let file) = item, file.hasPrefix("docs/") else { return nil }
                let shared = scratch.appending(path: file).path
                if FileManager.default.fileExists(atPath: shared) { return "`\(shared)`" }
                return config.staff.documentsOnly(earlier.role)
                    ? "`\(file)` was never saved, so use the notes for it" : "`\(file)` in your worktree"
            }
            if let notes = notes(of: earlier) { parts.append("notes with sources: `\(notes.path)`") }
            return parts.isEmpty
                ? nil : "- \(earlier.id), \(earlier.title) (\(earlier.role)): \(parts.joined(separator: "; "))"
        }
        if !given.isEmpty { lines.append("What earlier tasks left for you:\n" + given.joined(separator: "\n")) }
        return lines.joined(separator: "\n\n")
    }

    private func canWriteDocuments(_ task: PlanTask) -> Bool {
        config.staff.cards[task.role]?.permissions.contains(.documents) ?? false
    }
}

extension StaffLibrary {
    /// True for a card with D but not W.
    func documentsOnly(_ role: String) -> Bool {
        cards[role].map { $0.permissions.contains(.documents) && !$0.permissions.contains(.worktree) } ?? false
    }
}

extension SessionLog {
    /// The closing message of a run that ended well.
    static func closingText(_ url: URL) -> String? {
        ((try? read(url)) ?? []).reversed().lazy.filter { $0.kind == RunExecutor.agentEventKind }.compactMap { line in
            guard case .result(let result)? = try? JSONDecoder().decode(AgentEvent.self, from: Data(line.payload.utf8)),
                !result.isError, let text = result.text, !text.isEmpty
            else { return nil }
            return text
        }.first
    }
}

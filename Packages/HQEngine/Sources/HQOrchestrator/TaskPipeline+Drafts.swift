import Foundation
import GRDB
import HQGit
import HQModel
import HQStore

/// The rules for business roles, checked on what they wrote: the draft line, and contact details nobody supplied.
extension TaskPipeline {
    /// What must be fixed in the documents a task made; empty when they keep the rules.
    func draftProblems(_ task: PlanTask, worktree: URL) async throws -> [String] {
        let role = role(task, .work)
        let sells = config.staff.cards[role]?.department == .marketingAndSales
        guard CompanyRules.drafts[role] != nil || sells else { return [] }
        let supplied = sells ? try ownersWords() : ""
        var problems: [String] = []
        for (name, text) in documents(of: task, worktree: worktree) {
            if let expert = CompanyRules.drafts[role], !CompanyRules.startsAsDraft(text, role: role) {
                problems.append("\(name) must start with \"\(CompanyRules.draftLine(expert))\"")
            }
            var unknown: [String] = []
            for contact in sells ? CompanyRules.unknownContacts(in: text, supplied: supplied) : []
            where try await !inOwnersFiles(contact) {
                unknown.append(contact)
            }
            if !unknown.isEmpty {
                problems.append(
                    "\(name) has contact details the owner didn't supply: \(unknown.joined(separator: ", ")). "
                        + "Take them out, or put a placeholder")
            }
        }
        return problems
    }

    /// Whether the files the goal started from already have this contact.
    private func inOwnersFiles(_ contact: String) async throws -> Bool {
        guard repo.source != nil else { return false }
        let (git, repo) = (git.git, repo)
        return try await lane.run {
            (try? git.run(["grep", "-qiF", "-e", contact, repo.baseCommit], in: repo.repo)) != nil
        }
    }

    /// One more round for the writer when a rule is broken, or nil.
    func keepsRules(_ task: PlanTask, worktree: URL) async throws -> Step? {
        let problems = try await draftProblems(task, worktree: worktree)
        guard !problems.isEmpty else { return nil }
        try event(task.id, "task.rule_broken", ["problems": .string(problems.joined(separator: "; "))])
        return try await sendBack(task, notes: problems.joined(separator: "\n"), worktree: worktree)
    }

    /// The text documents the task made: the ones it declared, and any in the goal's documents folder that its
    /// `touches` cover or that no other task claims.
    private func documents(of task: PlanTask, worktree: URL) -> [(name: String, text: String)] {
        let others = plan.tasks.filter { $0.id != task.id }
        let saved =
            FileManager.default.enumerator(atPath: scratch.appending(path: "docs").path)?
            .compactMap { ($0 as? String).map { "docs/" + $0 } } ?? []
        let loose = saved.sorted().filter { file in
            guard !others.contains(where: { declared($0).contains(file) }) else { return false }
            return task.touches.contains { Touches.covers($0, file) } || !others.contains { claims($0, file) }
        }
        let files = declared(task) + task.touches + loose
        let kinds: Set = ["md", "txt", "html", "htm", "csv"]
        var seen: Set<String> = []
        return files.filter { seen.insert($0).inserted && kinds.contains(URL(filePath: $0).pathExtension.lowercased()) }
            .compactMap { file -> (name: String, text: String)? in
                for place in [scratch, worktree] {
                    if let text = try? String(contentsOf: place.appending(path: file), encoding: .utf8) {
                        return (file, text)
                    }
                }
                return nil
            }
    }

    private func declared(_ task: PlanTask) -> [String] {
        task.doneWhen.compactMap { if case .file(let file) = $0 { file } else { nil } }
    }

    private func claims(_ task: PlanTask, _ file: String) -> Bool {
        declared(task).contains(file) || task.touches.contains { Touches.covers($0, file) }
    }

    /// Everything the owner told this goal: the goal itself and every answer.
    private func ownersWords() throws -> String {
        let answers = try store.read { db in
            try String.fetchAll(
                db, sql: "SELECT answer FROM questions WHERE goal_id = ? AND answer IS NOT NULL", arguments: [goal.id])
        }
        return ([goal.title, goal.prompt] + answers).joined(separator: "\n")
    }
}

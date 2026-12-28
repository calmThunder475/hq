import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

/// A task in one of the owner's projects (owner change 23): the files they allowed, and the brief's own task.
extension TaskPipeline {
    static let briefTries = 2
    static let briefKind = "brief.unreadable"

    /// Files the owner allowed for this task, there while its run needs them and gone before anything is committed.
    func withAllowedFiles<T: Sendable>(
        _ task: String, worktree: URL, _ body: () async throws -> T
    ) async throws -> T {
        let files = try store.allowedFiles(goal: goal.id, task: task).sorted()
        guard !files.isEmpty else { return try await body() }
        let (git, repo) = (git, repo)
        for file in files where try !git.placeAllowed(file, repo, in: worktree) {
            try event(task, "file.not_there", [:])
        }
        let result: Result<T, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        for file in files { try git.removeAllowed(file, from: worktree) }
        return try result.get()
    }

    /// Keeps the brief this run ended with. Nil when this isn't the brief's task; a reply without one gets another try.
    func keepsBrief(_ task: PlanTask, text: String) async throws -> Step? {
        guard goal.purpose == .onboarding, task.id == Orchestrator.briefTask else { return nil }
        guard let found = ProjectBrief.find(in: text) else {
            guard try count(Self.briefKind, task: task.id) < Self.briefTries else {
                try fail(task.id, "It ended without a brief that HQ could read.")
                return .stop
            }
            try event(task.id, Self.briefKind, [:])
            return try continueWork(task, note: Prompts.briefAgain)
        }
        let leftOut = repo.leftOut ?? LeftOut()
        var brief = found
        // What was really read, from the log, when there is one; the reply's own list otherwise.
        let read = try readFiles()
        if !read.isEmpty { brief.files = read }
        brief.madeAt = store.now()
        brief = brief.cleaned(leftOut, redact: store.redactor.redact)
        // As it was when the copy was made: anything newer is a change to look at.
        try store.keepBrief(brief, of: goal.project, at: repo.fingerprint)
        try event(task.id, "brief.kept", ["files": .number(Double(brief.files.count))])
        return nil
    }

    /// What a task in a project is told besides its instructions: how many files are missing, how it builds, and for the
    /// brief's own tasks the history.
    func projectWords(_ task: PlanTask) throws -> String {
        guard goal.workspaceKind != .none else { return "" }
        let folder = try store.projectFolder(goal.project)
        var parts = [Prompts.leftOutNote(repo.leftOutCount ?? 0)].compactMap { $0 }
        if goal.purpose == .onboarding {
            if let old = folder?.brief { parts.append("HQ's brief from before, to bring up to date:\n\(old.words)") }
            parts.append(try git.facts(repo, since: folder?.briefed))
        } else {
            let commands = folder?.brief?.commands.map { "\($0.name): `\($0.command)`" } ?? []
            if !commands.isEmpty { parts.append("The project's own commands. " + commands.joined(separator: "; ")) }
            parts.append("Follow the project's own style and tools.")
        }
        return parts.filter { !$0.isEmpty }.map { "\n\n" + $0 }.joined()
    }

    /// The files this goal's runs read with the Read tool, by their path in the project.
    private func readFiles() throws -> [String] {
        let logs = try store.read { db in
            try SessionRecord.filter(Column("goal_id") == goal.id && Column("log_path") != nil).fetchAll(db)
        }.compactMap(\.logPath)
        let roots = try store.tasks(goal: goal.id).compactMap(\.worktree).map { CanonicalPath.resolve($0) + "/" }
        var files: Set<String> = []
        for log in logs {
            var asked: String?
            for line in try SessionLog.read(URL(filePath: log)) {
                let fields = (try? JSONDecoder().decode(JSONValue.self, from: Data(line.payload.utf8)))?.objectValue
                if line.kind == OwnerGate.askedKind {
                    asked = fields?["tool"] == "Read" ? fields?["input"]?["file_path"]?.stringValue : nil
                } else if line.kind == OwnerGate.decidedKind, let path = asked {
                    asked = nil
                    guard fields?["rule"]?.stringValue?.hasPrefix("path:") == true else { continue }
                    let whole = CanonicalPath.resolve(path)
                    if let root = roots.first(where: whole.hasPrefix) {
                        files.insert(String(whole.dropFirst(root.count)))
                    }
                }
            }
        }
        return files.sorted()
    }
}

extension HQStore {
    /// Left-out files the owner allowed for one task.
    func allowedFiles(goal: String, task: String) throws -> Set<String> {
        let prefix = "\(goal)/\(task)/"
        return try read { db in
            let all = try String.fetchAll(
                db, sql: "SELECT match FROM grants WHERE kind = 'file' AND revoked_at IS NULL")
            return Set(all.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
        }
    }
}

import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// A temporary copy leaves: one short last turn in its own session, so what it learned stays with the role.
extension Orchestrator {
    static let farewell = """
        Your work here is done and you're leaving the company. In one short reply, write down what the next person in \
        your role should know that isn't in the notes yet, as one fenced ```hq-lessons block: {"mine": ["for the \
        role"], "workspace": ["for everyone working in this project"]}. One line each, no secrets. If there's nothing \
        new, use empty lists. Don't use any tools.
        """

    /// False when it can't be said now (new starts are paused, or the usage limit is hit): ask again later.
    public func sayFarewell(_ employee: String, role: String) async throws -> Bool {
        guard startsPausedReason == nil, !health.isDegraded, limits.wake(after: store.now()) == nil else {
            return false
        }
        let last = try store.read { db in
            try SessionRecord.filter(
                Column("employee_id") == employee && Column("purpose") == RunPurpose.work.rawValue
                    && Column("cli_session_id") != nil
            ).order(Column("rowid").desc).fetchOne(db)
        }
        guard let last, let cli = last.cliSessionId, let goal = try store.goal(last.goalId),
            let folder = try store.tasks(goal: last.goalId).first(where: { $0.id == last.taskId })?.worktree,
            FileManager.default.fileExists(atPath: folder)
        else { return true }  // it never worked, or its session has no folder to go back to
        let brain = last.brain ?? .claudeCode
        if let desk = config.brains {
            guard desk.works(brain) else { return true }  // nobody else can open its session
            guard desk.limit(of: brain, after: store.now()) == nil else { return false }
        }
        await slots.ask([
            .init(goal: goal.id, task: last.taskId, role: role, project: goal.project, order: 99, needsEmployee: false)
        ])
        guard let seat = await slots.seat(goal: goal.id, task: last.taskId) else { return false }
        var request = RunRequest(
            goal: goal.id, task: last.taskId, role: role, purpose: .meeting, prompt: Self.farewell,
            workingDirectory: URL(filePath: folder), resume: Resume(sessionID: cli, note: Self.farewell))
        request.employee = employee
        request.brain = brain
        if config.router != nil { request.work = Work(kind: .question, size: .small) }
        let executor = RunExecutor(
            store: store, adapter: adapter, gate: gate, config: config, budget: BudgetMeter(),
            live: live)
        let ended: RunExecutor.Finished
        do {
            ended = try await executor.execute(request)
        } catch {
            await slots.give(back: seat)
            throw error
        }
        await slots.give(back: seat)
        if case .finished(let text) = ended.outcome, let lessons = HQLessons.find(in: text) {
            try keep(lessons, role: role, goal: goal)
        }
        return true
    }

    private func keep(_ lessons: HQLessons, role: String, goal: GoalRecord) throws {
        let notes = MemoryNotes(dataRoot: store.paths.dataRoot)
        if !lessons.mine.isEmpty {
            try notes.append(lessons.mine, to: notes.role(role), title: "Notes: \(role)", redactor: store.redactor)
        }
        if !lessons.workspace.isEmpty {
            let key = goal.workspacePath ?? "project:\(goal.project)"
            try notes.append(
                lessons.workspace, to: notes.workspace(key), title: "Workspace notes: \(key)", redactor: store.redactor)
        }
    }
}

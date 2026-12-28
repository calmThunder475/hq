import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

extension Orchestrator {
    func settle(_ goal: GoalRecord, plan: Plan, repo: GoalRepo, budget: BudgetMeter) throws -> GoalProgress {
        // The owner overturned the CEO's start of this plan.
        if try load(goal.id).state == .awaitingApproval { return .awaitingPlanApproval }
        // Discarded while its last runs were ending.
        guard try load(goal.id).state == .running else { return .failed([]) }
        let tasks = try store.tasks(goal: goal.id)
        if budget.exceeded, !tasks.allSatisfy({ $0.taskState == .done }) {
            try setGoal(goal.id) { $0.state = .budgetPaused }
            try note(goal: goal.id, "goal.budget_paused", [:])
            return .budgetPaused
        }
        let failed = tasks.filter { $0.taskState == .failed }.map(\.id).sorted()
        if !failed.isEmpty { return .failed(failed) }
        let waiting = tasks.filter { $0.taskState != .done && $0.taskState != .planned }
        if !waiting.isEmpty {
            return .waiting(
                Dictionary(uniqueKeysWithValues: waiting.compactMap { task in task.taskState.map { (task.id, $0) } }))
        }
        guard tasks.allSatisfy({ $0.taskState == .done }) else { return .waiting([:]) }
        if goal.purpose == .onboarding { return try finishOnboarding(goal, repo: repo) }
        let report = try makeReport(goal, plan: plan, tasks: tasks, repo: repo)
        try keep(report, goal: goal.id)
        try setGoal(goal.id) { $0.state = .readyToMerge }
        try note(goal: goal.id, "goal.ready_to_merge", [:])
        return .readyToMerge(report)
    }

    func keep(_ report: Report, goal: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let json = String(bytes: try encoder.encode(report), encoding: .utf8)
        try setGoal(goal) { $0.reportJson = json }
        try FileManager.default.createDirectory(at: git.paths.reports, withIntermediateDirectories: true)
        try Data(ReportRenderer.markdown(report).utf8).write(to: git.paths.reports.appending(path: "\(goal).md"))
    }

    func makeReport(_ goal: GoalRecord, plan: Plan, tasks: [TaskRecord], repo: GoalRepo) throws -> Report {
        let usage = try store.use(goal: goal.id)
        let lines = plan.tasks.map { task -> Report.TaskLine in
            let record = tasks.first { $0.id == task.id }
            return Report.TaskLine(
                id: task.id, title: task.title, role: task.role, phase: task.phase, state: record?.state ?? "planned",
                attempts: max(record?.attempt ?? 1, 1), reviewRounds: record?.reviewRound ?? 0,
                undeclared: record?.detail.map { $0.components(separatedBy: "\n").filter { !$0.isEmpty } } ?? [])
        }.sorted { $0.phase < $1.phase }
        var left = ["Review the branch, then choose Merge or Discard in the Inbox."]
        for line in lines where !line.undeclared.isEmpty {
            left.append("\(line.id) changed files it didn't declare: \(line.undeclared.joined(separator: ", "))")
        }
        let unchecked = try store.events(goal: goal.id).filter { $0.kind == "check.unchecked" }.map(\.payload)
        left += Set(unchecked).sorted().compactMap { payload in
            (try? Self.decoder.decode([String: String].self, from: Data(payload.utf8)))?["item"]
        }
        var report = Report(
            goal: goal.id, title: goal.title, size: plan.size, workspace: goal.workspaceKind, branch: repo.goalBranch,
            tasks: lines, files: try git.diffStats(repo),
            usage: Report.Usage(
                toolCalls: usage.toolCalls, tokens: usage.tokens, isIncomplete: usage.isIncomplete ? true : nil),
            left: left, generatedAt: store.now())
        let fallbacks = try store.events(goal: goal.id).filter { $0.kind == "skill.fallback" }.compactMap { event in
            (try? Self.decoder.decode([String: String].self, from: Data(event.payload.utf8)))
                .map { "\(event.taskId ?? "plan") (\($0["role"] ?? "?")): \($0["skills"] ?? "")" }
        }
        report.fallbacks = Array(Set(fallbacks)).sorted()
        let held = try store.events(goal: goal.id).filter { $0.kind == "meeting.held" }.compactMap {
            (try? Self.decoder.decode([String: JSONValue].self, from: Data($0.payload.utf8)))?["transcript"]?
                .stringValue
        }
        // A meeting that went on for another round keeps its notes in one file.
        report.meetings = held.enumerated().filter { !held[..<$0.offset].contains($0.element) }.map(\.element)
        report.documents = Self.documents(in: git.paths.scratch.appending(path: "\(goal.id)/docs"))
        report.routing = try store.usageSplit(goal: goal.id)
        report.large = try store.largeWork(goal: goal.id)
        report.repeats = try store.repeatedRuns(goal: goal)
        report.planningRuns = try store.read { db in
            try SessionRecord.filter(Column("goal_id") == goal.id && Column("task_id") == "plan").fetchCount(db)
        }
        return report
    }

    /// Every regular file under the goal's docs folder, relative and sorted; links aren't followed.
    static func documents(in folder: URL) -> [String] {
        let base = folder.standardizedFileURL.path + "/"
        guard
            let walker = FileManager.default.enumerator(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        else { return [] }
        var found: [String] = []
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }
            let path = url.standardizedFileURL.path
            if path.hasPrefix(base) { found.append(String(path.dropFirst(base.count))) }
        }
        return found.sorted()
    }
}

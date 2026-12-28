import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

/// Goals in the owner's own projects (owner change 23).
extension Orchestrator {
    // MARK: Planning

    /// Where the CEO reads while it plans: HQ's copy of the project, or the goal's scratch folder.
    func planningFolder(_ goal: GoalRecord) throws -> URL {
        guard goal.workspaceKind != .none else {
            let directory = git.paths.scratch.appending(path: goal.id)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        }
        return try goalRepo(goal).goalWorktree
    }

    /// What the CEO is told about the project: the brief, the newest history and what it may do there.
    func projectNote(_ goal: GoalRecord) throws -> String {
        guard goal.workspaceKind != .none else { return "" }
        let folder = try store.projectFolder(goal.project)
        let repo = try goalRepo(goal)
        let asked = try planCards(goal.id).contains { $0.kind == Card.understandKind }
        return "\n\n"
            + Prompts.project(
                brief: folder?.brief, facts: try git.facts(repo), leftOut: repo.leftOutCount ?? 0,
                readOnly: folder?.access == .readOnly, mayAsk: !asked)
    }

    /// What HQ checks in a plan for a project besides the usual rules.
    func projectIssues(_ goal: GoalRecord, _ plan: Plan) throws -> [ValidationIssue] {
        guard goal.workspaceKind != .none else { return [] }
        var issues: [ValidationIssue] = []
        if plan.understood?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            issues.append(
                ValidationIssue(
                    path: "understood", value: "missing", rule: "say first what you understood of the project",
                    example: #""understood": "Last work was on the login screen; 2 tests fail.""#))
        }
        let failing = try store.projectFolder(goal.project)?.brief?.failingTests ?? []
        if !failing.isEmpty, ContinueWords.isContinue(goal.title + "\n" + goal.prompt), !Self.fixesTestsFirst(plan) {
            issues.append(
                ValidationIssue(
                    path: "tasks", value: "\(failing.count) failing",
                    rule: "fix the project's failing tests first, in a "
                        + "build task every other build task depends on",
                    example: #"{"id": "fix-tests", "title": "Fix the failing tests", "phase": "build", ...}"#))
        }
        return issues
    }

    /// The first build task is about the tests, and every other build task comes after it.
    static func fixesTestsFirst(_ plan: Plan) -> Bool {
        let builds = plan.tasks.filter { $0.phase == .build }
        func after(_ id: String, _ other: String) -> Bool {
            var next = [id], seen: Set<String> = []
            while let current = next.popLast() {
                if current == other { return true }
                guard seen.insert(current).inserted else { continue }
                next += plan.tasks.first { $0.id == current }?.dependsOn ?? []
            }
            return false
        }
        return builds.contains { first in
            let words = (first.title + " " + first.instructions).lowercased()
            return words.contains("test") && (words.contains("fail") || words.contains("fix"))
                && builds.allSatisfy { $0.id == first.id || after($0.id, first.id) }
        }
    }

    /// The CEO's one question before planning in a project, as a card. Nil when it didn't ask, or already has.
    func understanding(_ goal: GoalRecord, reply outcome: RunOutcome) throws -> Card? {
        guard goal.workspaceKind != .none, case .finished(let text) = outcome,
            case .question(let question) = QuestionDetector.detect(text),
            try !planCards(goal.id).contains(where: { $0.kind == Card.understandKind })
        else { return nil }
        return Card(
            text: question.question, options: question.options, recommended: question.recommended,
            kind: Card.understandKind)
    }

    // MARK: Merge

    /// Everything the Merge sheet shows about the owner's folder right now.
    public func mergeLook(goal id: String) throws -> MergeLook {
        let goal = try load(id)
        guard goal.state == .readyToMerge, goal.workspaceKind != .none else { throw OrchestratorError.notMergeable(id) }
        let repo = try goalRepo(goal)
        let access = try repo.source.flatMap { try git.access?($0) }
        if goal.workspaceKind == .folder {
            let preview = try git.copyBackPreview(repo)
            return MergeLook(
                kind: .folder, access: access, files: preview.changes.count,
                removed: preview.changes.filter { $0.action == .delete }.count, conflicts: preview.conflicts)
        }
        let check = try git.preflight(repo)
        let uncommitted = check.problems.isEmpty ? [] : (try? git.uncommitted(in: repo.source ?? repo.repo)) ?? []
        return MergeLook(
            kind: .git, access: access, files: try git.diffStats(repo).count, branch: check.branch,
            behind: check.behind, problems: check.problems.map(\.description), uncommitted: uncommitted.count,
            goalBranch: repo.goalBranch)
    }

    /// The owner clicked Merge on a goal in one of their projects. Nothing else calls this: no run, no CEO decision.
    public func merge(goal id: String, way: MergeWay) throws -> MergeResult {
        let goal = try load(id)
        guard goal.state == .readyToMerge, goal.workspaceKind != .none else { throw OrchestratorError.notMergeable(id) }
        let repo = try goalRepo(goal)
        let approval = MergeApproval(approvalID: "merge-\(id)", goal: id)
        var payload: [String: JSONValue] = [:]
        if goal.workspaceKind == .folder {
            switch try git.copyBack(repo, approval: approval) {
            case .copied(let files): payload["files"] = .number(Double(files.count))
            case .conflicts(let files): return .conflicts(files)
            case .partial(_, let notCopied, let message):
                // Half a merge is no merge: what was copied goes back, and the owner can try again.
                try git.restoreFromBackup(repo)
                return .undone(message: message, files: notCopied)
            }
        } else {
            switch try git.mergeIntoOwner(repo, approval: approval, way: way) {
            case .merged(let commit): payload["commit"] = .string(commit)
            case .conflicts(let files): return .conflicts(files)
            }
            if case .into(let branch) = way { payload["into"] = .string(branch) }
            payload["branch"] = .string(repo.goalBranch)
        }
        try retire(repo, goal: id)
        try setGoal(id) { $0.state = .merged }
        try note(goal: id, "goal.merged", payload)
        try record(OwnerDecision(action: .merge, id: id, task: nil), goal: id)
        return .merged
    }

    /// The owner's newer commits, brought into HQ's copy; then the plan's own checks run again there, without a model.
    public func bringInOwnersCommits(goal id: String) async throws -> CatchUp {
        guard advancing.insert(id).inserted else { throw OrchestratorError.alreadyAdvancing(id) }
        defer { advancing.remove(id) }
        let goal = try load(id)
        guard goal.state == .readyToMerge, goal.workspaceKind == .git else { throw OrchestratorError.notMergeable(id) }
        let repo = try goalRepo(goal)
        let (after, conflicts) = try git.bringInOwnersCommits(repo)
        guard conflicts.isEmpty else { return CatchUp(conflicts: conflicts) }
        let json = String(bytes: try JSONEncoder().encode(after), encoding: .utf8)
        try setGoal(id) { $0.repoJson = json }
        let plan = try goal.planJson.map { try Self.decoder.decode(Plan.self, from: Data($0.utf8)) }
        var items: [DoneWhen] = []
        for case .command(let command) in plan?.tasks.flatMap(\.doneWhen) ?? []
        where !items.contains(.command(command)) { items.append(.command(command)) }
        let checked = await DoneWhenCheck(commands: commands).check(items, in: after.goalWorktree)
        try note(
            goal: id, "goal.caught_up",
            ["failures": .number(Double(checked.failures.count)), "checks": .number(Double(items.count))])
        if var report = goal.reportJson.flatMap({ try? Self.decoder.decode(Report.self, from: Data($0.utf8)) }) {
            report.files = try git.diffStats(after)
            report.left = checked.failures.map { "After your newest commits: \($0)" } + report.left
            try keep(report, goal: id)
        }
        return CatchUp(
            checks: items.count - checked.unchecked.count, failures: checked.failures.map(store.redactor.redact),
            unchecked: checked.unchecked)
    }

    // MARK: Onboarding

    /// HQ's own goal to understand a project, with a fixed plan: no planning run. It never changes the owner's folder and
    /// closes itself.
    @discardableResult
    public func createOnboarding(id: String, folder: ProjectFolderRecord, budget: GoalBudget) throws -> GoalRecord {
        let now = store.now()
        let isRefresh = folder.briefJson != nil
        let plan = Self.onboardingPlan(folder, roles: hiredRoles, isRefresh: isRefresh)
        var goal = GoalRecord(
            id: id, title: isRefresh ? "Look at \(folder.project) again" : "Get to know \(folder.project)",
            prompt: "Read the project and write its brief. Change nothing.", project: folder.project,
            workspaceKind: folder.kind, workspacePath: folder.path, state: .running, size: plan.size,
            budgetToolCalls: budget.toolCalls, budgetTokens: budget.tokens, createdAt: now, updatedAt: now)
        goal.purpose = .onboarding
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        goal.planJson = String(bytes: try encoder.encode(plan), encoding: .utf8)
        let record = goal
        try store.write { db in
            try record.insert(db)
            for task in plan.tasks {
                try TaskRecord(goalId: id, task: task, at: now).insert(db)
                for after in task.dependsOn {
                    try TaskEdgeRecord(goalId: id, taskId: task.id, afterTaskId: after, kind: "depends").insert(db)
                }
            }
        }
        try note(goal: id, "goal.created", ["title": .string(goal.title), "by": .string("hq")])
        return goal
    }

    static let briefTask = "brief"

    static func onboardingPlan(_ folder: ProjectFolderRecord, roles: Set<String>, isRefresh: Bool) -> Plan {
        func first(_ wanted: [String]) -> String { wanted.first(where: roles.contains) ?? "tech-lead" }
        let isCode = folder.kind == .git
        var brief = PlanTask(
            id: briefTask, role: isCode ? "tech-lead" : first(["business-analyst", "product-manager"]),
            title: isRefresh ? "Bring the brief up to date" : "Read the project and write its brief",
            instructions: Prompts.briefWork(isCode: isCode), doneWhen: [.review("the brief is there")], phase: .think)
        guard isCode else { return Plan(size: .small, ui: false, tasks: [brief]) }
        brief.dependsOn = ["check"]
        let check = PlanTask(
            id: "check", role: "qa-engineer", title: "See whether it builds and its tests pass",
            instructions: Prompts.briefCheck, doneWhen: [.review("what builds and what fails is written down")],
            phase: .think)
        return Plan(size: .small, ui: false, tasks: [check, brief])
    }

    /// The brief is kept: HQ's copy goes to the Trash and the goal is over. There is nothing to merge.
    func finishOnboarding(_ goal: GoalRecord, repo: GoalRepo) throws -> GoalProgress {
        try retire(repo, goal: goal.id)
        try setGoal(goal.id) { $0.state = .discarded }
        try closeCards(goal.id)
        try note(goal: goal.id, "goal.onboarded", ["project": .string(goal.project)])
        return .onboarded(goal.project)
    }
}

/// What the Merge sheet shows.
public struct MergeLook: Sendable, Equatable {
    public var kind: WorkspaceKind
    public var access: ProjectAccess?
    public var files: Int
    public var removed: Int
    /// The branch the owner is on.
    public var branch: String?
    /// Their commits since the goal started.
    public var behind: Int
    public var problems: [String]
    public var uncommitted: Int
    /// In a plain folder: files the owner changed too.
    public var conflicts: [String]
    public var goalBranch: String

    public init(
        kind: WorkspaceKind, access: ProjectAccess?, files: Int, removed: Int = 0, branch: String? = nil,
        behind: Int = 0, problems: [String] = [], uncommitted: Int = 0, conflicts: [String] = [],
        goalBranch: String = ""
    ) {
        (self.kind, self.access, self.files, self.removed) = (kind, access, files, removed)
        (self.branch, self.behind, self.problems, self.uncommitted) = (branch, behind, problems, uncommitted)
        (self.conflicts, self.goalBranch) = (conflicts, goalBranch)
    }

    public var canMergeInto: Bool { kind == .git && branch != nil && problems.isEmpty && behind == 0 }
}

public enum MergeResult: Sendable, Equatable {
    case merged
    /// Nothing was changed; these files differ on both sides.
    case conflicts([String])
    /// It stopped partway, and what was copied was put back.
    case undone(message: String, files: [String])
}

/// How bringing in the owner's newer commits went.
public struct CatchUp: Sendable, Equatable {
    public var conflicts: [String] = []
    public var checks = 0
    public var failures: [String] = []
    public var unchecked: [String] = []

    public init(conflicts: [String] = [], checks: Int = 0, failures: [String] = [], unchecked: [String] = []) {
        (self.conflicts, self.checks, self.failures, self.unchecked) = (conflicts, checks, failures, unchecked)
    }
}

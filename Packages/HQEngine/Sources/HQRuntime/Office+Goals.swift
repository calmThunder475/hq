import Foundation
import GRDB
import HQAdapters
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// A goal as M4's plain trial list shows it.
public struct GoalSummary: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var state: GoalState
    /// The Report as Markdown, when the goal has one.
    public var report: String?
    /// Tasks done out of planned.
    public var done: Int
    public var planned: Int
    /// Why the goal stopped, when moving it threw, or why it isn't moving.
    public var problem: String?
    /// The plan's tasks, in plan order (trial-run finding 6).
    public var tasks: [TaskSummary] = []
    /// Running, but nothing works and stuck tasks hold the rest up.
    public var stalled: Bool = false
    /// Given while new work is paused: HQ starts it by itself later.
    public var queued: Bool = false
    /// Planning stopped, and a card in the Inbox says why.
    public var needsOwner: Bool = false
    /// While planning: which CEO run, since when, and when it was last heard from (trial-run finding 15).
    public var activity: String?
    /// Why its plan waits for the owner and wasn't the CEO's to start.
    public var approvalReason: String?
    /// The tasks that will use the web, for the plan's card.
    public var webTasks: [String] = []
    /// The title of the goal it waits for: its work starts from that goal's files once it's merged.
    public var waitsFor: String?
    /// The most it may use, when the owner set that, and what it used so far.
    public var budget = GoalBudget()
    public var used = GoalUse()
    /// When the owner gave it to the CEO.
    public var started = Date.distantPast
    /// In a project of the owner's: which, and what the CEO understood of it (owner change 23).
    public var project: String?
    public var understood: String?
    /// How it was merged there, in words.
    public var mergedAs: String?

    public init(
        id: String, title: String, state: GoalState, report: String?, done: Int, planned: Int, problem: String?
    ) {
        self.id = id
        self.title = title
        self.state = state
        self.report = report
        self.done = done
        self.planned = planned
        self.problem = problem
    }

    public var stateLine: String {
        switch state {
        case .planning: needsOwner ? "Planning stopped" : queued ? "Queued" : "Planning…"
        case .awaitingApproval: "Waiting for your plan approval"
        case .running where waitsFor != nil: "Waiting for \u{201C}\(waitsFor ?? "")\u{201D}"
        case .running: (stalled ? "Not moving · " : "") + "\(done) of \(planned) tasks done"
        case .budgetPaused: "Paused: its budget is used up"
        case .readyToMerge: "Report ready"
        case .merged: mergedAs ?? "Merged into HQ's copy"
        case .discarded: "Discarded"
        case .failed: "Stopped"
        }
    }

    public var isFinished: Bool { state == .merged }
    /// The CEO is at it now.
    public var isPlanning: Bool { state == .planning && !queued && !needsOwner }

    /// "Started at 4:02 PM", or with the day when that wasn't today.
    public func startedLine(now: Date, calendar: Calendar = .current) -> String {
        let time = started.formatted(date: .omitted, time: .shortened), word = queued ? "Added" : "Started"
        guard !calendar.isDate(started, inSameDayAs: now) else { return "\(word) at \(time)" }
        let isThisYear = calendar.isDate(started, equalTo: now, toGranularity: .year)
        let day = started.formatted(isThisYear ? .dateTime.day().month() : .dateTime.day().month().year())
        return "\(word) \(day) at \(time)"
    }

    /// What comes next, for a board with only this goal on it.
    public var nextStep: String {
        switch state {
        case .planning where needsOwner: "Next: answer the card in your Inbox."
        case .planning where queued: "Next: HQ starts it by itself when new work can start."
        case .planning: "Next: the CEO makes the plan and gives the tasks to the team."
        case .awaitingApproval: "Next: approve the plan in your Inbox."
        case .running where waitsFor != nil:
            "Next: finish and merge \u{201C}\(waitsFor ?? "")\u{201D}. This goal then starts by itself, from its files."
        case .running: "Next: the team finishes the tasks. Then the Report comes to your Inbox."
        case .budgetPaused: "Next: raise its budget or stop it, in your Inbox."
        case .readyToMerge: "Next: read the Report, then merge or discard the work."
        case .merged where project != nil: "Next: press ⌘N for the next goal in \u{201C}\(project ?? "")\u{201D}."
        case .merged, .discarded: "Next: bring the work into your project, or press ⌘N for a new goal."
        case .failed: "Next: read what went wrong, then discard the goal or give it again."
        }
    }
}

/// An employee's question or a meeting's decision card, waiting for the owner.
public struct PendingQuestion: Sendable, Equatable, Identifiable {
    public var id: String
    public var goal: String
    public var task: String
    public var text: String
    public var options: [String]
    public var recommended: String?
    /// `decision` for a meeting's card, `stuck` for a task out of tries, `plan` for a goal the CEO couldn't plan;
    /// `technical`, `product`, `access` or `prose` for an employee's question.
    public var kind: String
    public var goalTitle = ""

    /// The answer that sends a meeting's decision card back to the room; nil for any other card.
    public func anotherRound(_ text: String) -> String? {
        kind == "decision" ? Orchestrator.anotherRound(text) : nil
    }

    /// "Coffee shop website · t5", so the owner knows what a card is about.
    public var about: String {
        if goal == CapAdvice.goal { return "The office" }
        let title = goalTitle.isEmpty ? goal : goalTitle
        return ["plan", "web", "after", "understand"].contains(kind) ? title : "\(title) · \(task)"
    }

    public var heading: String {
        switch kind {
        case "decision": "The team needs your decision"
        case "brain": "A brain reached its limit"
        case "stuck": "A task is stuck and needs you"
        case "plan": "The CEO couldn't make a plan"
        case "understand": "The CEO has a question before it plans"
        case CapAdvice.kind: "Work is waiting for a free slot"
        case "gstack": "There is a newer gstack"
        case "web": "This goal needs the web"
        case "after": "The goal this one waits for was discarded"
        case "size": "A task asks for a bigger model"
        case WorkloadCheck.hireKind: "Work is waiting for people"
        default: "A question for you"
        }
    }

    public init(
        id: String, goal: String, task: String, text: String, options: [String], recommended: String?, kind: String
    ) {
        self.id = id
        self.goal = goal
        self.task = task
        self.text = text
        self.options = options
        self.recommended = recommended
        self.kind = kind
    }
}

extension GoalRecord {
    /// Being planned or worked on, so nothing but HQ (or a card) holds it up.
    var isUnderWay: Bool { state == .planning || state == .running }
}

extension Office {
    /// Every goal but the demo, newest first.
    public func goals() throws -> [GoalSummary] {
        let records = try store.read { db in
            try GoalRecord.filter(Column("id") != DemoGoal.id).order(Column("created_at").desc).fetchAll(db)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let paused = pauseReason
        return try records.map { goal in
            let tasks = try store.tasks(goal: goal.id)
            let report = goal.reportJson.flatMap { try? decoder.decode(Report.self, from: Data($0.utf8)) }
            let plan = goal.planJson.flatMap { try? JSONDecoder().decode(Plan.self, from: Data($0.utf8)) }
            let order = plan?.tasks.map(\.id) ?? []
            let routes = try routes(goal, plan: plan)
            let summaries = tasks.map { task in
                var summary = TaskSummary(
                    id: task.id, title: task.title, role: task.role, state: task.taskState ?? .planned,
                    dependsOn: plan?.tasks.first { $0.id == task.id }?.dependsOn ?? [], detail: task.detail)
                summary.route = routes[task.id]
                summary.modelName = summary.route.map { router.catalog.name($0.model) }
                return summary
            }.sorted { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
            let stall = goal.state == .running ? GoalStall.reason(summaries) : nil
            var summary = GoalSummary(
                id: goal.id, title: goal.title, state: goal.state, report: report.map(ReportRenderer.markdown),
                done: tasks.filter { $0.taskState == .done }.count, planned: tasks.count,
                problem: lastError[goal.id]
                    ?? (goal.state == .planning || goal.state == .running ? paused.map { "Waiting: \($0)" } : nil)
                    ?? stall)
            summary.tasks = summaries
            summary.started = goal.createdAt
            if goal.workspaceKind != .none {
                (summary.project, summary.understood) = (goal.project, plan?.understood)
                if goal.state == .merged { summary.mergedAs = try mergedAs(goal.id) }
            }
            (summary.budget, summary.used) = (goal.budget, try store.use(goal: goal.id))
            if goal.state == .awaitingApproval, let plan, !orchestrator.webAlwaysAllowed() {
                summary.webTasks = Orchestrator.webTasks(plan, staff: staff).map(\.title)
            }
            if goal.state == .awaitingApproval { summary.approvalReason = try approvalReason(goal.id) }
            (summary.stalled, summary.waitsFor) = (stall != nil, Self.waitsFor(goal, among: records))
            if goal.state == .planning { try addPlanning(to: &summary, paused: paused != nil) }
            return summary
        }
    }

    private func addPlanning(to summary: inout GoalSummary, paused: Bool) throws {
        let planning = try planning(summary.id)
        summary.needsOwner = planning.needsOwner
        summary.queued = paused && planning.activity == nil && !planning.needsOwner
        if planning.asks {
            summary.problem = "The CEO has a question first. Answer it in the Inbox."
        } else if planning.needsOwner {
            summary.problem = "The CEO couldn't make a plan. Answer the card in the Inbox, or discard the goal."
        } else if let activity = planning.activity {
            summary.problem = lastError[summary.id]
            summary.activity = activity.line(now: setup.clock.now())
        } else if !summary.queued, summary.problem == nil {
            summary.activity = "Starting the CEO's planning run"
        }
    }

    /// "Merged into main", or "In your project as the branch hq/…".
    private func mergedAs(_ goal: String) throws -> String? {
        let event = try store.events(goal: goal).last { $0.kind == "goal.merged" }
        let fields = event.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: Data($0.payload.utf8)) }
        if let branch = fields?["into"]?.stringValue { return "Merged into \(branch)" }
        if let branch = fields?["branch"]?.stringValue { return "In your project as the branch \(branch)" }
        return "Merged into your folder"
    }

    private static func waitsFor(_ goal: GoalRecord, among records: [GoalRecord]) -> String? {
        guard goal.state == .running, goal.repoJson == nil, let other = goal.afterGoalId else { return nil }
        return records.first { $0.id == other && $0.state != .merged }?.title
    }

    public func questions() throws -> [PendingQuestion] {
        let (records, titles) = try store.read { db in
            let goals = try GoalRecord.fetchAll(db).map { ($0.id, $0.title) }
            return (
                try QuestionRecord.filter(Column("state") == "pending").order(Column("created_at")).fetchAll(db),
                Dictionary(uniqueKeysWithValues: goals)
            )
        }
        return records.map { record in
            let options =
                (try? JSONDecoder().decode([HQQuestion.Option].self, from: Data(record.optionsJson.utf8))) ?? []
            var question = PendingQuestion(
                id: record.id, goal: record.goalId, task: record.taskId, text: record.question,
                options: options.map { option in option.detail.map { "\(option.label): \($0)" } ?? option.label },
                recommended: record.recommended, kind: record.kind ?? "technical")
            question.goalTitle = titles[record.goalId] ?? ""
            return question
        }
    }

    /// Goals that move on by themselves at launch and whenever work can start again: queued, being planned or being
    /// worked on. One that waits for the owner stays put: its cards are in the Inbox, and no run starts.
    func unfinishedGoals() throws -> [String] {
        try store.read { db in
            try GoalRecord.filter(Column("id") != DemoGoal.id).order(Column("created_at")).fetchAll(db)
        }.filter(\.isUnderWay).map(\.id)
    }

    /// What a goal in Planning is doing: whether its plan's card waits for the owner, and its CEO run.
    struct Planning {
        var needsOwner: Bool
        /// The card is the CEO's one question, not a plan that failed.
        var asks: Bool
        var activity: PlanActivity?
    }

    func planning(_ goal: String) throws -> Planning {
        try store.read { db in
            let mine = Column("goal_id") == goal && Column("task_id") == "plan"
            let open = try QuestionRecord.filter(mine && Column("state") == "pending").fetchAll(db)
            let (card, asks) = (!open.isEmpty, open.contains { $0.kind == "understand" })
            let runs = try SessionRecord.filter(mine).order(Column("rowid")).fetchAll(db)
            guard let run = runs.last, run.state == "running" else {
                return Planning(needsOwner: card, asks: asks)
            }
            let activity = PlanActivity(run: runs.count, started: run.startedAt, log: run.logPath)
            return Planning(needsOwner: card, asks: asks, activity: activity)
        }
    }

    /// Starts a goal: in HQ's own copy of the project's folder when the owner added one, else in HQ's own work folder.
    @discardableResult
    public func startGoal(
        title: String, prompt: String, project: String = Project.general, budget: GoalBudget = GoalBudget(),
        brain: Brain? = nil
    ) async throws -> String {
        let id = Self.goalID(title, suffix: String(UUID().uuidString.prefix(6)).lowercased())
        let folder = try store.projectFolder(project)
        try await orchestrator.createGoal(
            id: id, title: title, prompt: prompt, kind: folder?.kind ?? .none,
            source: folder.map { URL(filePath: $0.path) }, budget: budget, project: project, brain: brain)
        Task { await self.kick(id) }
        return id
    }

    /// A lowercase slug of the title with a short suffix, within the 48 characters a goal name may have.
    static func goalID(_ title: String, suffix: String) -> String {
        var slug = ""
        for character in title.lowercased() {
            if character.isASCII, character.isLetter || character.isNumber {
                slug.append(character)
            } else if !slug.isEmpty, slug.last != "-" {
                slug.append("-")
            }
        }
        slug = String(slug.prefix(40)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return (slug.isEmpty ? "goal" : slug) + "-" + suffix
    }

    /// Only the owner changes a goal's budget; one that waited for it goes on.
    public func setBudget(_ goal: String, _ budget: GoalBudget) async throws {
        try await orchestrator.setBudget(goal, budget)
        Task { await self.kick(goal) }
    }

    public func stopGoal(_ goal: String) async throws { try await orchestrator.stopGoal(goal) }

    public func answer(question id: String, _ answer: String) async throws {
        guard var card = try store.read({ db in try QuestionRecord.fetchOne(db, key: id) }) else { return }
        if card.goalId == CapAdvice.goal {
            // The office's own card: no goal waits for it, and no answer changes the cap.
            (card.state, card.answer, card.answeredAt) = ("answered", answer, store.now())
            let answered = card
            try store.write { db in try answered.update(db) }
            if card.kind == WorkloadCheck.hireKind, answer.hasPrefix(WorkloadCheck.hireYes) {
                try await hire(card.taskId)
            }
            if card.kind == Self.gstackKind, answer.hasPrefix(Self.upgrade) { Task { await self.upgradeGstack() } }
            return
        }
        let goal = card.goalId
        if let closed = try await owner(of: goal).close(answering: id, answer) {
            if let next = closed.restartedAs { Task { await self.kick(next) } }
            kickWaiting(for: goal)
            return
        }
        try await owner(of: goal).answerQuestion(id, answer: answer)
        Task { await self.kick(goal) }
    }

    public func approvePlan(_ goal: String) async throws {
        try await owner(of: goal).approvePlan(goal)
        Task { await self.kick(goal) }
    }

    public func merge(_ goal: String) async throws {
        try await owner(of: goal).merge(goal: goal)
        kickWaiting(for: goal)
    }

    /// Discards a goal wherever it stands; its worktrees go to the Trash.
    public func discard(_ goal: String) async throws {
        try await owner(of: goal).discard(goal: goal)
        kickWaiting(for: goal)
    }

    /// Goals that waited for this one: they start from its merged files, or ask the owner when it was discarded.
    func kickWaiting(for goal: String) {
        let waiting = (try? store.goals(after: goal)) ?? []
        for next in waiting { Task { await self.kick(next.id) } }
    }
}

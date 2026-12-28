import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

extension Orchestrator {
    /// A plan, or why there is none.
    enum Draft {
        case plan(ValidatedPlan)
        case problem(PlanProblem)
        case question(Card)
    }

    /// Plans the goal. A plan the CEO couldn't make becomes a card in the Inbox, kept in the database: until the
    /// owner answers it nothing plans the goal again, and it's still there after a relaunch (trial finding 15).
    func plan(_ goal: GoalRecord) async throws -> PlanProblem? {
        if let card = try planCards(goal.id).last, card.state == "pending" {
            return PlanProblem(title: "The CEO's plan needs you", detail: card.question)
        }
        let draft = try await draftPlan(goal)
        // Discarded while the CEO was planning.
        guard try load(goal.id).state == .planning else { return nil }
        switch draft {
        case .plan(let validated):
            try accept(validated, for: goal)
            return nil
        case .problem(let problem):
            try filePlanCard(problem, goal: goal.id)
            return problem
        case .question(let card):
            let (now, redactor) = (store.now(), store.redactor)
            try store.write { db in
                try card.redacted(redactor).insert(db, goal: goal.id, task: "plan", session: "", at: now)
            }
            try note(goal: goal.id, task: "plan", "plan.asked", [:])
            return PlanProblem(title: "The CEO has a question first", detail: card.text)
        }
    }

    /// The CEO's planning run with the repair loop: up to 2 re-asks; a refusal or empty reply ends it at once. When
    /// a bigger plan is drafted again on Large and that goes wrong, the plan HQ already had is the plan.
    func draftPlan(_ goal: GoalRecord) async throws -> Draft {
        let directory: URL, project: String
        do {
            (directory, project) = (try planningFolder(goal), try projectNote(goal))
        } catch let error as HQGitError {
            return .problem(PlanProblem(title: "HQ can't work in this project", detail: error.description))
        }
        return try await draftPlan(goal, in: directory, project: project)
    }

    private func draftPlan(_ goal: GoalRecord, in directory: URL, project: String) async throws -> Draft {
        let context = try linkedContext(goal)
        let others = try store.otherGoals(than: goal)
        let executor = RunExecutor(
            store: store, adapter: adapter, gate: gate, config: config, budget: BudgetMeter(),
            live: live)
        var reask: String?
        var issues: [ValidationIssue] = []
        var spare: ValidatedPlan?
        let prompt = goal.prompt + project + Prompts.otherGoals(others) + (try ownerPlanNote(goal.id))
        var work = WorkClassifier.planning(prompt: goal.prompt, realProject: goal.workspaceKind != .none)
        // Runs before a relaunch count too, so planning can't start over and over (trial finding 23).
        let used = try planRuns(goal.id)
        guard used < PlanRepair.maxRuns else {
            return .problem(
                PlanProblem(
                    title: "The CEO planned this \(used) times without a plan HQ can use",
                    detail: "It stops here until you say how to go on."))
        }
        // A small plan that failed twice gets its last try on Large.
        if used == PlanRepair.maxReasks { work.kind = .largePlanning }
        for attempt in (used + 1)...PlanRepair.maxRuns {
            var request = RunRequest(
                goal: goal.id, task: "plan", role: "ceo", purpose: .plan, attempt: attempt,
                prompt: Prompts.ceoPlan(
                    goal: prompt, title: goal.title, reask: reask, roles: config.hiredRoles.sorted(),
                    staff: config.staff),
                workingDirectory: directory)
            request.work = config.router == nil ? nil : work
            let outcome = try await executor.lead(request).outcome
            if let card = try understanding(goal, reply: outcome) { return .question(card) }
            switch try reading(outcome, goal: goal, context: context) {
            case .problem(let problem):
                return try kept(spare, goal: goal.id) ?? .problem(problem)
            case .plan(let validated):
                guard try plansAgain(goal, validated, work: work, attempt: attempt) else { return .plan(validated) }
                spare = validated
                work = Work(kind: .largePlanning, size: validated.plan.size, risky: work.risky)
                reask = nil
                continue
            case .issues(let found): issues = found
            }
            // The larger model's plan has a problem: the one HQ already has is good, so no more tries.
            if let kept = try kept(spare, goal: goal.id) { return kept }
            reask = PlanRepair.reask(issues)
            work.kind = attempt == PlanRepair.maxReasks ? .largePlanning : work.kind
        }
        return .problem(
            PlanProblem(
                title: "The CEO's plan still didn't validate after \(PlanRepair.maxReasks) re-asks",
                detail: issues.map(\.description).joined(separator: "\n")))
    }

    /// The plan in a reply; in a project of the owner's it must also say what was understood, and fix failing tests first.
    private func reading(_ outcome: RunOutcome, goal: GoalRecord, context: PlanContext) throws -> Reading {
        let reading = Self.read(outcome, context: context)
        guard case .plan(let validated) = reading else { return reading }
        let missing = try projectIssues(goal, validated.plan)
        return missing.isEmpty ? reading : .issues(missing)
    }

    /// Planning runs since the goal was given or the owner last answered its plan card. One that HQ's quitting cut
    /// short doesn't count.
    func planRuns(_ goal: String) throws -> Int {
        let since = try planCards(goal).last?.answeredAt ?? .distantPast
        return try store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == goal && Column("task_id") == "plan" && Column("state") != "stopped"
                    && Column("started_at") >= since
            ).fetchCount(db)
        }
    }

    func kept(_ spare: ValidatedPlan?, goal: String) throws -> Draft? {
        guard let spare else { return nil }
        try note(goal: goal, task: "plan", "router.kept_plan", ["size": .string(spare.plan.size.rawValue)])
        return .plan(spare)
    }

    enum Reading {
        case plan(ValidatedPlan)
        case issues([ValidationIssue])
        case problem(PlanProblem)
    }

    static func read(_ outcome: RunOutcome, context: PlanContext) -> Reading {
        guard case .finished(let text) = outcome else { return .problem(unfinished(outcome)) }
        switch PlanReply.classify(text) {
        case .empty: return .problem(PlanProblem(title: "The CEO's plan was empty", detail: ""))
        case .refusal(let reply): return .problem(PlanProblem(title: "The CEO didn't make a plan", detail: reply))
        case .malformed:
            return .issues([
                ValidationIssue(
                    path: "$", value: "not JSON", rule: "the reply must contain one JSON object",
                    example: "a ```json block with the whole plan")
            ])
        case .json(let data):
            switch PlanValidator.validate(json: data, context: context) {
            case .success(let validated): return .plan(validated)
            case .failure(let failure): return .issues(failure.issues)
            }
        }
    }

    static func unfinished(_ outcome: RunOutcome) -> PlanProblem {
        let title = "The CEO's planning run didn't finish"
        return switch outcome {
        case .silent:
            PlanProblem(
                title: "The CEO's planning run went silent", detail: "It sent nothing for too long, so HQ stopped it.")
        case .limited(let resets):
            PlanProblem(
                title: title,
                detail: "Your usage limit is reached\(resets.map { "; it resets at \($0.formatted())" } ?? "").")
        case .errored(let text): PlanProblem(title: title, detail: text)
        default: PlanProblem(title: title, detail: "It \(RunExecutor.name(outcome)).")
        }
    }

    // MARK: The plan's card

    func planCards(_ goal: String) throws -> [QuestionRecord] {
        try store.read { db in
            try QuestionRecord.filter(Column("goal_id") == goal && Column("task_id") == "plan")
                .order(Column("rowid")).fetchAll(db)
        }
    }

    func filePlanCard(_ problem: PlanProblem, goal: String) throws {
        let now = store.now()
        let redactor = store.redactor
        let text = [problem.title + ".", problem.detail].filter { !$0.isEmpty }.joined(separator: "\n\n")
        try store.write { db in
            try Card(
                text: text, options: [.init(label: Card.again, detail: "The CEO plans it once more")],
                kind: Card.planKind
            ).redacted(redactor).insert(db, goal: goal, task: "plan", session: "", at: now)
        }
        try note(goal: goal, task: "plan", "plan.problem", ["title": .string(problem.title)])
    }

    /// What the owner wrote on the last plan card, for the CEO's next try; nothing for a plain "Try again".
    func ownerPlanNote(_ goal: String) throws -> String {
        let cards = try planCards(goal)
        let asked = cards.last { $0.kind == Card.understandKind && $0.answer != nil }
        let said =
            asked.map { "\n\nYou asked the owner:\n\($0.question)\nThe owner answered:\n\($0.answer ?? "")" } ?? ""
        guard let last = cards.last, last.kind != Card.understandKind, let answer = last.answer,
            !answer.hasPrefix(Card.again)
        else { return said }
        return said + "\n\nYour last plan didn't work out. The owner says:\n\(answer)"
    }

    func planContext(_ goal: GoalRecord) -> PlanContext {
        Self.planContext(goal, config: config)
    }

    static func planContext(_ goal: GoalRecord, config: OrchestratorConfig) -> PlanContext {
        PlanContext(
            hiredRoles: config.hiredRoles, isRealWorkspace: goal.workspaceKind != .none,
            documentsOnlyRoles: Set(config.staff.cards.keys.filter(config.staff.documentsOnly)),
            rolePermissions: config.staff.cards.mapValues(\.permissions),
            departments: config.staff.cards.mapValues(\.department))
    }

    func accept(_ validated: ValidatedPlan, for goal: GoalRecord) throws {
        let now = store.now()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(bytes: try encoder.encode(validated.plan), encoding: .utf8)
        let estimate = try GoalEstimate.tokens(validated.plan, store)
        let waits = try ownersPlan(validated, estimate: estimate)
        let costly = estimate > (try store.decisionRights().usageThreshold)
        // The demo is recorded: nobody decides anything.
        let decision =
            waits != nil || goal.id == DemoGoal.id
            ? nil
            : Self.planDecision(goal, validated.plan, estimate: estimate, topic: costly ? .bigGoal : .plan, at: now)
        let store = store
        try store.write { db in
            guard var record = try GoalRecord.fetchOne(db, key: goal.id), record.state == .planning else { return }
            record.planJson = json
            record.size = validated.plan.size
            record.afterGoalId = validated.plan.afterGoal.flatMap { $0 == GoalLinks.none ? nil : $0 }
            record.state = waits == nil ? .running : .awaitingApproval
            record.updatedAt = now
            try record.update(db)
            if let decision { try store.insert(decision, db) }
            for task in validated.plan.tasks {
                try TaskRecord(goalId: goal.id, task: task, at: now).insert(db)
                for after in task.dependsOn {
                    try TaskEdgeRecord(goalId: goal.id, taskId: task.id, afterTaskId: after, kind: "depends").insert(db)
                }
                for after in validated.serialisedAfter[task.id] ?? [] {
                    try TaskEdgeRecord(goalId: goal.id, taskId: task.id, afterTaskId: after, kind: "serial").insert(db)
                }
            }
        }
        try note(
            goal: goal.id, "goal.planned",
            [
                "tasks": .number(Double(validated.plan.tasks.count)), "needs_approval": .bool(waits != nil),
                "estimate": .number(Double(estimate)), "why": .string(waits ?? ""),
            ])
        if let decision {
            try note(goal: goal.id, TaskPipeline.decidedKind, ["topic": .string(decision.topic.rawValue)])
        }
    }

    /// Why this plan waits for the owner's Approve plan, or nil when the CEO starts it (plan part 14).
    func ownersPlan(_ validated: ValidatedPlan, estimate: Int) throws -> String? {
        let rights = try store.decisionRights()
        if validated.needsApproval { return "It works in one of your own folders." }
        if estimate > rights.usageThreshold {
            guard !rights.ceoDecides(.bigGoal) else { return nil }
            return "It may use about \(GoalEstimate.words(estimate)) tokens, over your limit of "
                + "\(GoalEstimate.words(rights.usageThreshold))."
        }
        return rights.ceoDecides(.plan) ? nil : "You asked to see every plan first."
    }

    /// M and L goals are planned on Large: when the first guess was a small goal and the plan came back bigger, the
    /// CEO plans it once more there. A pin, or a planning run that was on Large anyway, keeps the plan.
    func plansAgain(_ goal: GoalRecord, _ validated: ValidatedPlan, work: Work, attempt: Int) throws -> Bool {
        guard config.router != nil, work.kind == .smallPlanning, validated.plan.size != .small,
            attempt <= PlanRepair.maxReasks
        else { return false }
        let last = try store.read { db in
            try SessionRecord.filter(Column("goal_id") == goal.id && Column("task_id") == "plan")
                .order(Column("rowid").desc).fetchOne(db)
        }?.route
        guard let last, !last.pinned, last.tier < .large else { return false }
        try note(goal: goal.id, task: "plan", "router.plan_again", ["size": .string(validated.plan.size.rawValue)])
        return true
    }
}

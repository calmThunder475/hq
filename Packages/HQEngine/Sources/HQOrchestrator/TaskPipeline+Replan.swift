import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// The CEO changes a running plan (trial findings 19 and 20): another role, better instructions, or a task put in
/// front, when a task can't be done as planned or the owner asks for it.
extension TaskPipeline {
    /// How often the CEO may re-plan one task by itself; the owner may ask as often as they like.
    static let maxOwnReplans = 2
    static let replannedKind = "task.replanned"
    static let answered = "The owner answered: "
    static let ceoAsks = "The CEO asks: "

    /// What the owner wrote, when their last answer asks for a new plan for this task.
    static func replanRequest(_ record: TaskRecord) -> String? {
        for note in [record.resumeNote, record.notes] {
            guard let note, note.hasPrefix(answered) else { continue }
            let answer = String(note.dropFirst(answered.count))
            let words = answer.lowercased().components(separatedBy: "\n\nwhat went wrong before:").first ?? ""
            let asks = words.range(of: "\\bre-?plan", options: .regularExpression) != nil
            let refuses =
                words.range(of: "\\b(don'?t|do not|no|without) [^.]{0,20}re-?plan", options: .regularExpression) != nil
            // The latest answer decides; an older one never comes back.
            guard !words.hasPrefix(Card.ceoSuggests.lowercased()) else { return nil }
            return words.hasPrefix(Card.suggestionPrefix.lowercased()) || (asks && !refuses) ? answer : nil
        }
        return nil
    }

    /// The owner asked for a new plan for this task, on a card or in their own words: the CEO makes it before
    /// anything runs. Nil when they didn't.
    func ownerReplans(_ task: PlanTask, _ record: TaskRecord, worktree: URL) async throws -> Step? {
        guard hasCEO, let words = try Self.replanRequest(record) ?? answerToCEO(record) else { return nil }
        try update(task.id) { $0.set(.working, at: store.now()) }
        // Only what went wrong: earlier questions and answers go to the CEO by themselves, and never pile up on a card.
        let why = Self.reason(try record.detail ?? lastQuestion(task.id) ?? "")
        if let step = try await ceoReplans(task, why: why, owner: words, worktree: worktree) { return step }
        guard try load(task.id).taskState != .paused else { return .stop }
        let detail = ["\(Self.couldNot) for \"\(task.title)\".", why].filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        var card = Card.stuck(detail)
        if GoalLinks.namesAGoal(goal.title + "\n" + goal.prompt) { card.options += try closing(words: why) }
        try file(task, card, .decision, resumePurpose: nil, detail: detail)
        return .stop
    }

    /// The owner's answer to the CEO's own question goes back to the CEO: "Close t3 and create a new task" means
    /// nothing to the employee (trial finding 25).
    func answerToCEO(_ record: TaskRecord) throws -> String? {
        guard try lastQuestion(record.id)?.hasPrefix(Self.ceoAsks) == true,
            let note = [record.resumeNote, record.notes].compactMap({ $0 }).first(where: { $0.hasPrefix(Self.answered) }
            )
        else { return nil }
        let answer = String(note.dropFirst(Self.answered.count))
        return answer.hasPrefix(Card.again) ? nil : answer
    }

    func lastQuestion(_ task: String) throws -> String? {
        try store.read { db in
            try QuestionRecord.filter(Column("goal_id") == goal.id && Column("task_id") == task)
                .order(Column("rowid").desc).fetchOne(db)
        }?.question
    }

    /// Asks the CEO for a change of plan. Nil when it couldn't give a usable one: the owner decides then. With
    /// `needsChange` a second try of the same task isn't an answer: what it lacks would still be missing.
    func ceoReplans(
        _ task: PlanTask, why: String, owner: String?, needsChange: Bool = false, worktree: URL
    ) async throws -> Step? {
        guard hasCEO else { return nil }
        let answers = try answered(task.id)
        var reask: String?
        var kind = task.phase == .build ? WorkKind.replan : .escalation
        for attempt in 1...3 {
            let prompt = Prompts.changePlan(
                task, plan: plan, goal: goal.prompt, why: why, owner: owner, handover: handover(task, .meeting),
                roles: config.hiredRoles.sorted(), staff: config.staff, needsChange: needsChange,
                reask: [Prompts.settled(answers), reask].compactMap { $0 }.joined(separator: "\n\n"),
                goals: try store.otherGoals(than: goal))
            guard let text = try await consult("ceo", task, kind: kind, prompt: prompt, worktree: worktree),
                let reply = ReplanBlock.find(in: text)
            else { return nil }
            if let words = Self.asksAgain(reply, answers) {
                guard attempt == 1 else { return nil }
                (reask, kind) = (words, .escalation)
                continue
            }
            let isSecond = kind != .replan
            switch try read(
                reply, for: task, why: why, owner: owner, needsChange: needsChange, isSecond: isSecond)
            {
            case .step(let step): return step
            case .lookAgain:
                kind = .escalation
                continue
            case .again(let words): reask = words
            case .nothing: return nil
            }
            kind = .escalation
            if attempt == 2 { return nil }
        }
        return nil
    }

    private enum Reading {
        case step(Step)
        /// The CEO isn't sure: the same question once more, on Large.
        case lookAgain
        /// What was wrong with the reply.
        case again(String)
        case nothing
    }

    // Carries out one reply, or says what is wrong with it.
    // swiftlint:disable:next function_parameter_count
    private func read(
        _ reply: ReplanBlock, for task: PlanTask, why: String, owner: String?, needsChange: Bool, isSecond: Bool
    ) throws -> Reading {
        switch reply.decision {
        case .close: return .step(try askToClose(task, reply, detail: why))
        case .owner:
            if !isSecond, config.router != nil, reply.isUnsure { return .lookAgain }
            return .step(try askOwner(task, reply, detail: why))
        case .retry:
            if needsChange, owner == nil {
                return .again(
                    "Trying again isn't an answer here: what is missing would still be missing. Change the plan.")
            }
            guard let instructions = reply.instructions, !instructions.isEmpty else { return .nothing }
            if let step = try ownersPlanChange(task, reply, nil, why: why, owner: owner) { return .step(step) }
            return .step(try retry(task, reply, instructions, why: why, owner: owner))
        case .change:
            return try change(task, reply, why: why, owner: owner)
        }
    }

    private func change(_ task: PlanTask, _ reply: ReplanBlock, why: String, owner: String?) throws -> Reading {
        switch PlanValidator.revise(plan, replacing: task.id, with: reply.tasks ?? [], context: try context()) {
        case .failure(let issues): return .again(PlanRepair.reaskChange(issues.issues))
        case .success(let revised):
            if let step = try ownersPlanChange(task, reply, revised, why: why, owner: owner) { return .step(step) }
            try apply(revised, to: task, why: why, reply: owner == nil ? reply : nil)
            return .step(.stop)
        }
    }

    private func retry(_ task: PlanTask, _ reply: ReplanBlock, _ instructions: String, why: String, owner: String?)
        throws -> Step
    {
        try event(task.id, Self.replannedKind, ["why": .string(why)])
        let change: @Sendable (inout TaskRecord) -> Void = {
            $0.reviewRound = 0
            ($0.sessionId, $0.resumePurpose, $0.resumeNote) = (nil, nil, nil)
            $0.notes = "The CEO re-planned this task. Do this:\n\(instructions)"
        }
        if owner == nil {
            try decide(
                task, replanDecision(task, reply, why: why), card: replanCard(task, reply, why: why),
                reason: .decision, resumePurpose: nil, change: change)
        } else {
            try update(task.id, change)
        }
        return .next(Self.firstPurpose(task))
    }

    /// The change is the owner's to make: it touches one of their topics, it leaves out something they asked for, or
    /// they want to be asked. Nil when the CEO may go ahead.
    private func ownersPlanChange(
        _ task: PlanTask, _ reply: ReplanBlock, _ revised: RevisedPlan?, why: String, owner: String?
    ) throws -> Step? {
        guard owner == nil else { return nil }
        let rights = try store.decisionRights()
        let steps = revised.map { new in new.plan.tasks.filter { new.changed.contains($0.id) } } ?? []
        let asked = (steps.map(\.instructions) + [reply.instructions ?? ""]).joined(separator: "\n")
        let lost = Self.lost(task, steps, reply, goal: goal.prompt, isRetry: revised == nil)
        var note: String?
        if let topic = OwnerTopics.find(inInstructions: asked) {
            note = "This is always yours to decide: \(topic.title.lowercased())."
        } else if !lost.isEmpty, !rights.ceoDecides(.planScope) {
            note = "It leaves out: \(lost.joined(separator: "; "))."
        } else if !rights.ceoDecides(.replan) {
            note = "You asked to hear about changes to a plan."
        }
        guard let note else { return nil }
        try file(
            task, replanCard(task, reply, why: "\(note)\n\n\(why)"), .decision, resumePurpose: nil, detail: why)
        return .stop
    }

    /// What the owner asked for that a change leaves out: what the CEO says itself, and every check or file of the old
    /// task that no new one has. A working document under `docs/` counts only when the goal names it.
    static func lost(_ old: PlanTask, _ new: [PlanTask], _ reply: ReplanBlock, goal: String, isRetry: Bool) -> [String]
    {
        let said = (reply.drops ?? []).filter { !$0.isEmpty }
        guard !isRetry else { return said }
        let kept = new.flatMap(\.doneWhen)
        return said
            + old.doneWhen.filter { !kept.contains($0) }.compactMap { item in
                switch item {
                case .file(let file):
                    let name = URL(filePath: file).lastPathComponent
                    return file.hasPrefix("docs/") && !goal.contains(name) ? nil : "the file \(file)"
                case .command(let command): return "the check \(command)"
                default: return nil
                }
            }
    }

    private func replanDecision(_ task: PlanTask, _ reply: ReplanBlock, why: String) -> DecisionRecord {
        decision(
            .replan, task, "How does \u{201C}\(task.title)\u{201D} go on? \(Condense.log(why, limit: 600))",
            choice: Condense.log(reply.summary(task), limit: 1_000), why: reply.why ?? "",
            rule: reply.rule ?? "Changing a plan is the CEO's, as long as it drops nothing you asked for")
    }

    /// The CEO's change as a card: its first button makes it, in the CEO's hands again.
    private func replanCard(_ task: PlanTask, _ reply: ReplanBlock, why: String) -> Card {
        Card(
            text: "\u{201C}\(task.title)\u{201D} can't go on as planned. \(why)",
            options: [.init(label: Card.replanAsSuggested, detail: Condense.log(reply.summary(task), limit: 1_000))],
            recommended: Card.replanAsSuggested, kind: "technical")
    }

    /// The CEO's own question to the owner, with the CEO's options as buttons.
    func askOwner(_ task: PlanTask, _ reply: ReplanBlock, detail: String) throws -> Step {
        let question = reply.question.map { "\(Self.ceoAsks)\($0.replacing("\n\n", with: "\n"))\n\n" } ?? ""
        var card = Card.stuck(question + detail)
        if let options = reply.options, !options.isEmpty {
            card.options = options
            card = try workingClose(card.recommending(reply.recommended))
        }
        try file(task, card, .decision, resumePurpose: nil, detail: question + detail)
        return .stop
    }

    /// Stores the changed plan in one write, with its record when the CEO decided it. The task starts afresh when what
    /// it now waits for is done; finished tasks, and every other task's state, stay as they are.
    func apply(_ revised: RevisedPlan, to task: PlanTask, why: String, reply: ReplanBlock?) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(bytes: try encoder.encode(revised.plan), encoding: .utf8)
        let now = store.now()
        let goalID = goal.id
        let card = reply.map { screened(replanCard(task, $0, why: why)).card.redacted(store.redactor) }
        let record = reply.map { replanDecision(task, $0, why: why) }
        try store.write { db in
            guard var goal = try GoalRecord.fetchOne(db, key: goalID), goal.state == .running else { return }
            if var record {
                var undo = DecisionUndo(planBefore: goal.planJson, planAfter: json)
                (undo.card, undo.reason) = (card, .decision)
                undo.edges = try TaskEdgeRecord.filter(Column("goal_id") == goalID).fetchAll(db)
                undo.tasks = try revised.changed.compactMap {
                    try TaskRecord.fetchOne(db, key: ["goal_id": goalID, "id": $0])
                }
                undo.added = revised.changed.filter { id in !undo.tasks.contains { $0.id == id } }
                record.undoJson = undo.json
                record.affectsJson = DecisionRecord.json(revised.changed)
                try store.insert(record, db)
            }
            goal.planJson = json
            goal.updatedAt = now
            try goal.update(db)
            for new in revised.plan.tasks where revised.changed.contains(new.id) {
                var record = TaskRecord(goalId: goalID, task: new, at: now)
                if new.id == task.id, let old = try TaskRecord.fetchOne(db, key: ["goal_id": goalID, "id": new.id]) {
                    (record.worktree, record.branch, record.createdAt) = (old.worktree, old.branch, old.createdAt)
                    record.attempt = old.attempt
                    if old.taskState == .paused { record.set(.paused, at: now) }
                    try record.update(db)
                } else {
                    try record.insert(db)
                }
            }
            try TaskEdgeRecord.filter(Column("goal_id") == goalID).deleteAll(db)
            for item in revised.plan.tasks {
                for after in item.dependsOn {
                    try TaskEdgeRecord(goalId: goalID, taskId: item.id, afterTaskId: after, kind: "depends").insert(db)
                }
                for after in revised.serialisedAfter[item.id] ?? [] {
                    try TaskEdgeRecord(goalId: goalID, taskId: item.id, afterTaskId: after, kind: "serial").insert(db)
                }
            }
        }
        try event(
            task.id, Self.replannedKind,
            ["why": .string(why), "tasks": .string(revised.changed.joined(separator: ", "))])
        if let record { try event(task.id, Self.decidedKind, ["topic": .string(record.topic.rawValue)]) }
    }

    /// A task that can't be done as planned: the CEO changes the plan, and only when that doesn't work out does the
    /// owner hear. Never a bigger model: it would meet the same wall (trial findings 19 and 23).
    func blockedByPlan(
        _ task: PlanTask, _ blocker: Blocker, reason: String, suggestion: String?, ran: String? = nil, worktree: URL
    ) async throws -> Step {
        try event(task.id, "task.cannot", ["cause": .string(blocker.rawValue), "reason": .string(reason)])
        let why =
            "The \(Self.role(task, .work)) can't do it as planned: \(reason)"
            + (suggestion.map { "\nIt suggests: \($0)" } ?? "")
        if blocker == .inputs, let card = try missingGoal(task, why) {
            try file(task, card, .decision, resumePurpose: nil, detail: why)
            return .stop
        }
        if try count(Self.replannedKind, task: task.id) < Self.maxOwnReplans,
            let step = try await ceoReplans(
                task, why: why, owner: nil, needsChange: blocker.needsNewPlan, worktree: worktree)
        {
            return step
        }
        // Paused while the CEO was thinking: it stays paused, and says so again when it goes on.
        guard try load(task.id).taskState != .paused else { return .stop }
        let card = Card.cannot(task, reason: reason, suggestion: suggestion, blocker: blocker, ran: ran)
        try file(task, card, .question)
        return .stop
    }
}

extension Prompts {
    static let changeBlock = """
        End your reply with one fenced ```hq-replan block, one of:
        {"decision": "change", "tasks": [task, ...]}: the tasks to put in this one's place, in the plan's format. One \
        of them keeps this task's id, because later tasks wait for it; the others get new ids. You can give it to \
        another role, change its instructions, or put a task in front of it that makes what's missing.
        {"decision": "retry", "instructions": "..."}: only when the same role can do it with clearer instructions.
        {"decision": "owner", "question": "...", "options": [{"label": "A", "detail": "..."}], "recommended": "A"}: \
        only for something the owner alone can decide, or when you can't tell what they would want. Never ask again \
        what they have answered, in other words either.
        {"decision": "close", "question": "...", "after_goal": "a goal's id"}: when no change of plan can help \
        because this goal needs another goal's work. The owner closes it with one click, and HQ starts it again by \
        itself when that goal is merged. Leave "after_goal" out when there is nothing to wait for.
        Add "why" (one sentence) and "rule" (what in the goal, the plan, the handbook or the owner's earlier answers \
        settles it) to a change or a retry. When a change leaves out anything the owner asked for, or makes "done" \
        mean less, list it in "drops": ["..."]; the owner then decides.
        """

    // swiftlint:disable function_parameter_count
    /// A task can't go on as planned: the CEO changes the plan around it.
    static func changePlan(
        _ task: PlanTask, plan: Plan, goal: String, why: String, owner: String?, handover: String, roles: [String],
        staff: StaffLibrary, needsChange: Bool, reask: String?, goals: [GoalRecord] = []
    ) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let json = (try? encoder.encode(plan)).flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
        var text = """
            You are HQ's CEO. Task \(task.id), "\(task.title)" (\(task.role)), can't go on as planned.
            Goal: \(goal)\(otherGoals(goals, planning: false))
            What happened:
            \(why)
            \(owner.map { "The owner says, and decides:\n\($0)\n" } ?? "")
            Your staff (use only these roles):
            \(staffList(roles, staff: staff))

            The whole plan:
            ```json
            \(json)
            ```

            \(handover)

            Change as little as you can, and don't redo what's done. Check first whether what's missing is already in \
            an earlier task's documents or notes: HQ hands those over to every task that depends on it. Only roles \
            with Web can look things up. Roles with D but not W save documents under `docs/` and nothing else. Never \
            suggest changing HQ's settings, permissions or sandbox.
            \(needsChange && owner == nil ? "Trying the same task again won't help: something has to change." : "")
            Never decide these yourself: \(ownersCalls).

            \(changeBlock)
            """
        if let reask, !reask.isEmpty { text += "\n\n" + reask }
        return text
    }
    // swiftlint:enable function_parameter_count
}

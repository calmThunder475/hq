import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// The CEO's part in a running task (M4; owner change 13): answering an employee's question or passing it to a
/// colleague, and changing the plan when a task failed. All of it needs a CEO role card; the owner's topics always
/// reach the owner.
extension TaskPipeline {
    /// How many times the CEO may route questions for one task before they all go to the owner.
    static let maxRoutedQuestions = 3

    var hasCEO: Bool { config.staff.cards["ceo"] != nil }

    /// A short read-only run about this task, by the CEO or a colleague; nil when it didn't finish.
    func consult(_ role: String, _ task: PlanTask, kind: WorkKind, prompt: String, worktree: URL) async throws
        -> String?
    {
        var request = RunRequest(
            goal: goal.id, task: task.id, role: role, purpose: .meeting, prompt: prompt, workingDirectory: worktree)
        if config.router != nil { request.work = Work(kind: kind, size: task.size) }
        guard case .finished(let text) = try await executor.lead(request).outcome else { return nil }
        return text
    }

    func count(_ kind: String, task: String) throws -> Int {
        try store.read { db in
            try EventRecord.filter(Column("goal_id") == goal.id && Column("task_id") == task && Column("kind") == kind)
                .fetchCount(db)
        }
    }

    /// The question a finished run asks, if it asks one. A question block always stops the task; one in prose only when
    /// the task's files aren't there yet.
    func question(in text: String, _ task: PlanTask, worktree: URL) async throws -> Card? {
        switch QuestionDetector.detect(text) {
        case nil: return nil
        case .question(let block):
            return Card(
                text: block.question, options: block.options, recommended: block.recommended,
                kind: block.kind ?? "technical")
        case .invalid(let text, let note):
            return Card(text: "\(text)\n\nHQ couldn't read the question block: \(note)", kind: "invalid")
        case .prose(let text):
            let files = task.doneWhen.filter { if case .file = $0 { true } else { false } }
            guard !files.isEmpty,
                !(await checks.check(files, in: worktree, documents: store.paths.scratch.appending(path: goal.id)))
                    .failures.isEmpty
            else { return nil }
            return Card(text: text, kind: "prose")
        }
    }

    /// An employee asks something. The CEO answers it or passes it to a colleague, and the asker resumes. Only the
    /// owner's topics, and what the CEO is unsure about, become a card, with the CEO's recommendation first.
    func asks(_ task: PlanTask, text: String, worktree: URL) async throws -> Step? {
        guard let question = try await question(in: text, task, worktree: worktree) else { return nil }
        if hasCEO, question.kind == "decision",
            let step = try await holdMeeting(
                task, question: HQQuestion(question), worktree: worktree)
        {
            return step
        }
        guard hasCEO, try count("question.routed", task: task.id) < Self.maxRoutedQuestions else {
            try file(task, question)
            return .stop
        }
        let rights = try store.decisionRights()
        let mayDecide = Self.ownersTopic(question) == nil && rights.ceoDecides(.question, about: question.text)
        var route = try await askCEO(question, task, rights, mayDecide, kind: .question, worktree: worktree)
        if mayDecide, config.router != nil, route?.decides != true {
            // Unsure on Medium: one look on Large before the owner hears.
            route = try await askCEO(question, task, rights, true, kind: .escalation, worktree: worktree) ?? route
        }
        if mayDecide, let route, let step = try await settle(question, task, route, rights, worktree: worktree) {
            return step
        }
        try file(task, question.recommending(route?.recommendation))
        return .stop
    }

    /// The owner's topic a question is about, if any.
    static func ownersTopic(_ question: Card) -> DecisionTopic? {
        if question.kind == "access" { return .permissions }
        return ownersTopic(in: question.words)
    }

    static func ownersTopic(in text: String) -> DecisionTopic? {
        OwnerTopics.find(in: text) ?? (OptionScreen.proposesWidening(text) ? .permissions : nil)
    }

    // swiftlint:disable:next function_parameter_count
    private func askCEO(
        _ question: Card, _ task: PlanTask, _ rights: DecisionRights, _ mayDecide: Bool, kind: WorkKind, worktree: URL
    ) async throws -> RouteBlock? {
        let prompt = Prompts.route(
            question, from: Self.role(task, .work), task: task, goal: goal.prompt, roles: config.hiredRoles.sorted(),
            mayDecide: mayDecide, ownerWantsToHear: rights.askMe.compactMap(\.about))
        return try await consult("ceo", task, kind: kind, prompt: prompt, worktree: worktree).flatMap(
            RouteBlock.find(in:))
    }

    /// Carries out what the CEO said. Nil when it isn't the CEO's to say after all.
    private func settle(
        _ question: Card, _ task: PlanTask, _ route: RouteBlock, _ rights: DecisionRights, worktree: URL
    ) async throws -> Step? {
        let role = Self.role(task, .work)
        var note: String
        var choice: String
        var rule = route.rule ?? ""
        var topic = DecisionTopic.question
        if route.route == .colleague {
            guard let colleague = route.role, colleague != role, config.hiredRoles.contains(colleague),
                let text = try await consult(
                    colleague, task, kind: .question,
                    prompt: Prompts.quickQuestion(question.text, from: role, task: task, goal: goal.prompt),
                    worktree: worktree)
            else { return nil }
            note = "You asked the \(colleague), through the CEO. Their answer:\n\(text)"
            choice = "Asked the \(colleague.replacingOccurrences(of: "-", with: " ")): \(text)"
            if rule.isEmpty { rule = "It is in the \(colleague.replacingOccurrences(of: "-", with: " "))'s field" }
            try event(
                task.id, "question.quick",
                ["from": .string(role), "to": .string(colleague), "question": .string(question.text)])
        } else {
            if !route.decides {
                // Unsure, and the owner leaves that to the CEO too.
                guard rights.ceoDecides(.unsure) else { return nil }
                (topic, rule) = (.unsure, "You let the CEO decide what it is unsure about")
            }
            guard let answer = route.recommendation else { return nil }
            note = "The CEO answered your question:\n\(answer)"
            choice = answer
        }
        guard Self.ownersTopic(in: choice) == nil else { return nil }
        note += "\n\nIf this doesn't settle it, ask again with an hq-question block."
        let words = note
        try event(task.id, "question.routed", ["route": .string(route.route.rawValue)])
        try decide(
            task,
            decision(
                topic, task, question.text, options: question.options.map(\.label),
                choice: Condense.log(choice, limit: 1_000), why: route.why ?? "", rule: rule),
            card: question.recommending(choice)
        ) {
            $0.resumePurpose = RunPurpose.work.rawValue
            $0.resumeNote = words
        }
        return .resumeWork
    }

    /// A task that failed its reviews, or a goal that failed its own: the CEO changes the plan once, or the owner decides.
    func replanned(_ task: PlanTask, why: String, resumePurpose: RunPurpose?, worktree: URL) async throws -> Step {
        if try count(Self.replannedKind, task: task.id) == 0,
            let step = try await ceoReplans(
                task, why: why, owner: nil, needsChange: task.phase != .build, worktree: worktree)
        {
            return step
        }
        guard try load(task.id).taskState != .paused else { return .stop }
        try block(task.id, .decision, resumePurpose: resumePurpose, detail: why)
        return .stop
    }

    func screened(_ card: Card) -> (card: Card, removed: [String]) {
        var question = card
        let screened = OptionScreen.screen(question.options, recommended: question.recommended)
        if !screened.removed.isEmpty {
            question.options = screened.options
            question.recommended = screened.recommended
            question.text += OptionScreen.note(screened.removed)
        }
        return (hasCEO ? question.withReplan() : question, screened.removed)
    }

    /// Puts a question in the Inbox (without any option that would change HQ's guardrails) and blocks the task on it.
    func file(
        _ task: PlanTask, _ card: Card, _ reason: BlockReason = .question, resumePurpose: RunPurpose? = .work,
        detail: String? = nil
    ) throws {
        let (question, removed) = screened(card)
        if !removed.isEmpty {
            try event(task.id, "question.options_removed", ["labels": .string(removed.joined(separator: ", "))])
        }
        try block(task.id, reason, resumePurpose: resumePurpose, detail: detail, card: question)
    }
}

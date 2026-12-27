import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// The brain a task works on, and what happens when that brain's plan is used up (owner changes 19 and 20).
extension TaskPipeline {
    /// Who may do this run, the first choice first.
    func brains(_ task: PlanTask, _ purpose: RunPurpose, kept: Brain?, _ desk: BrainDesk) -> [Brain] {
        guard purpose == .work else { return desk.leads }
        let needsWeb = Orchestrator.webTasks(plan, staff: config.staff).contains { $0.id == task.id }
        return desk.workers(task.role, staff: config.staff, goal: goal.brain, kept: kept, needsWeb: needsWeb)
    }

    /// Work keeps the brain it began on; planning, reviews and checks have the main one.
    func chooseBrain(_ task: PlanTask, _ purpose: RunPurpose) throws -> Brain {
        guard let desk = config.brains else { return .claudeCode }
        let record = try load(task.id)
        let brain: Brain
        if let kept = record.brain, purpose == .work, record.resumeNote?.contains(Card.waitForReset) == true,
            desk.works(kept)
        {
            return kept
        } else if let asked = Card.goesOn(record.resumeNote), desk.works(asked) {
            brain = asked
        } else {
            brain = desk.first(of: brains(task, purpose, kept: record.brain, desk), now: store.now())
        }
        if purpose == .work, record.brain != brain { try update(task.id) { $0.brain = brain } }
        return brain
    }

    /// The brain a stored session ran on.
    func ranOn(_ session: String) throws -> Brain {
        try store.read { db in
            try SessionRecord.filter(Column("goal_id") == goal.id && Column("cli_session_id") == session)
                .order(Column("rowid").desc).fetchOne(db)
        }?.brain ?? .claudeCode
    }

    /// Nobody else can do it, or the owner chose to wait.
    func sleepOnLimit(_ id: String, _ brain: Brain) async throws {
        guard let wake = config.brains?.limit(of: brain, after: store.now()) else { return }
        try update(id) {
            $0.wakeAt = wake
            $0.set(.asleep, at: store.now())
        }
        try event(
            id, "task.asleep", ["until": .number(wake.timeIntervalSince1970), "brain": .string(brain.rawValue)])
        try await clock.sleep(until: wake)
    }

    enum Handover { case moved, asked, nobody }

    /// The brain's plan is used up: the CEO moves the task to the next Ready one and says so, or the owner is asked. It
    /// never buys more of a plan, and never changes accounts.
    func movesOn(_ task: PlanTask, from brain: Brain, resetsAt: Date?, _ purpose: RunPurpose) throws -> Handover {
        let now = store.now()
        guard let desk = config.brains,
            let next = desk.next(
                of: brains(task, purpose, kept: try load(task.id).brain, desk), after: brain, now: now)
        else { return .nobody }
        desk.limit(brain, until: resetsAt ?? now.addingTimeInterval(Self.unknownReset.timeInterval))
        try event(task.id, "brain.limited", ["brain": .string(brain.rawValue)])
        let card = Card.brainLimit(task, brain, next)
        guard try store.decisionRights().ceoDecides(.modelSize) else {
            try update(task.id) { $0.resumeNote = nil }
            try block(task.id, .question, resumePurpose: purpose, detail: nil, card: card)
            return .asked
        }
        try decide(
            task,
            decision(
                .modelSize, task, "\(brain.title) reached its plan's limit. What should \"\(task.title)\" go on with?",
                options: card.options.map(\.label), choice: Card.goOn(next),
                why: "Its work so far is kept, and nothing is bought. New tasks go back when the limit resets.",
                rule: "A task goes on with your next brain when a plan is used up"), card: nil
        ) {
            if purpose == .work { $0.brain = next }
            $0.resumePurpose = purpose.rawValue
            $0.resumeNote = "\(brain.title) reached its plan's limit, so you take over this task."
        }
        return .moved
    }

    /// When the tool doesn't say when its limit resets, HQ tries it again after this long.
    static let unknownReset = Duration.seconds(5 * 3600)
}

extension RunExecutor {
    /// A run that plans or advises: on the main brain, and on the next one when its plan is used up.
    func lead(_ base: RunRequest) async throws -> Finished {
        guard let desk = config.brains else { return try await execute(base) }
        var request = base
        request.brain = desk.first(of: desk.leads, now: store.now())
        while true {
            let finished = try await execute(request)
            guard case .limited(let resetsAt) = finished.outcome,
                let next = desk.next(of: desk.leads, after: request.brain, now: store.now())
            else { return finished }
            desk.limit(
                request.brain,
                until: resetsAt ?? store.now().addingTimeInterval(TaskPipeline.unknownReset.timeInterval))
            request.brain = next
            request.sessionID = nil
        }
    }
}

extension Card {
    static let brainKind = "brain"
    static let waitForReset = "Wait until the limit resets"
    static func goOn(_ brain: Brain) -> String { "Go on with \(brain.title)" }

    /// The brain an answer or a note goes on with.
    static func goesOn(_ note: String?) -> Brain? {
        note.flatMap { note in Brain.allCases.first { note.contains(goOn($0)) } }
    }

    /// A brain's plan is used up, and the owner wants to be asked.
    static func brainLimit(_ task: PlanTask, _ brain: Brain, _ next: Brain) -> Card {
        Card(
            text:
                "\(brain.title) reached its plan's limit while working on \"\(task.title)\". The work so far is kept.",
            options: [
                .init(
                    label: goOn(next),
                    detail: next == .local
                        ? "It runs on this Mac, slower and less capable" : "It uses your \(next.account) plan from here"
                ),
                .init(label: waitForReset, detail: "The task sleeps until then"),
            ], recommended: goOn(next), kind: brainKind)
    }
}

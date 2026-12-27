import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQStore

/// Goals that build on another goal (trial finding 28): the wait for it, the start from its merged files, and the one
/// click that closes a goal and starts it again later with the same plan.
extension Orchestrator {
    /// A closed goal, and the one that takes its place.
    public struct Closed: Sendable, Equatable {
        public var restartedAs: String?
    }

    func linkedContext(_ goal: GoalRecord) throws -> PlanContext {
        var context = planContext(goal)
        context.otherGoals = Set(try store.otherGoals(than: goal).map(\.id))
        context.namesAGoal = GoalLinks.namesAGoal(goal.title + "\n" + goal.prompt)
        return context
    }

    /// Nothing runs and nothing is spent until the goal it builds on is merged. When that one was discarded, the owner
    /// says how to go on.
    func holdForGoal(_ goal: GoalRecord) throws -> GoalProgress? {
        guard goal.repoJson == nil, let id = goal.afterGoalId else { return nil }
        let other = try store.goal(id)
        if other?.state == .merged { return nil }
        if other == nil || other?.state == .discarded {
            let card = Card.after(other?.title ?? id), now = store.now()
            try store.write { db in
                try card.insert(db, goal: goal.id, task: Card.afterKind, session: "", at: now)
            }
        }
        return .waitingForGoal(id)
    }

    /// The merged repo a goal starts from.
    func baseRepo(_ goal: GoalRecord) throws -> GoalRepo? {
        guard goal.workspaceKind == .none, let id = goal.afterGoalId, let json = try store.goal(id)?.repoJson else {
            return nil
        }
        return try Self.decoder.decode(GoalRepo.self, from: Data(json.utf8))
    }

    /// Carries out an answer that closes the goal, and starts it again when the answer says so. Nil when the answer
    /// is any other one. The closed goal's history is kept; its files go to the Trash, as with Discard.
    public func close(answering id: String, _ answer: String) async throws -> Closed? {
        guard let question = try store.read({ db in try QuestionRecord.fetchOne(db, key: id) }),
            let closing = Card.closes(answer, question)
        else { return nil }
        guard question.state == "pending" else { throw OrchestratorError.notAnswerable(id) }
        let goal = try load(question.goalId)
        let target = closing.restarts ? try store.awaited(by: goal, words: answer) : nil
        try await discard(goal: goal.id)
        let now = store.now()
        try store.write { db in
            guard var record = try QuestionRecord.fetchOne(db, key: id) else { return }
            (record.state, record.answer, record.answeredAt) = ("answered", answer, now)
            try record.update(db)
        }
        try note(goal: goal.id, "question.answered", ["id": .string(id)])
        guard closing.restarts else { return Closed() }
        return Closed(restartedAs: try startAgain(goal, after: target))
    }

    /// The same goal once more. With a goal to wait for it keeps its plan; without one the CEO plans it again and
    /// names the goal it needs.
    private func startAgain(_ old: GoalRecord, after target: GoalRecord?) throws -> String {
        let now = store.now()
        var new = GoalRecord(
            id: try nextID(old.id), title: old.title, prompt: old.prompt, project: old.project,
            workspaceKind: old.workspaceKind, workspacePath: old.workspacePath, budgetToolCalls: old.budgetToolCalls,
            budgetTokens: old.budgetTokens, createdAt: now, updatedAt: now)
        new.restartOf = old.id
        new.brain = old.brain
        var plan =
            target == nil ? nil : old.planJson.flatMap { try? Self.decoder.decode(Plan.self, from: Data($0.utf8)) }
        if let target, plan != nil {
            plan?.afterGoal = target.id
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            new.planJson = String(bytes: try encoder.encode(plan), encoding: .utf8)
            (new.afterGoalId, new.state, new.size) = (target.id, .running, plan?.size)
        }
        let record = new, tasks = plan?.tasks ?? []
        try store.write { db in
            try record.insert(db)
            for task in tasks { try TaskRecord(goalId: record.id, task: task, at: now).insert(db) }
            if !tasks.isEmpty {
                for var edge in try TaskEdgeRecord.filter(Column("goal_id") == old.id).fetchAll(db) {
                    edge.goalId = record.id
                    try edge.insert(db)
                }
            }
            // What the owner said about the web still holds.
            let web = Column("goal_id") == old.id && Column("task_id") == Card.webKind && Column("answer") != nil
            if var card = try QuestionRecord.filter(web).order(Column("rowid").desc).fetchOne(db) {
                (card.id, card.goalId) = ("q-\(record.id)-web-1", record.id)
                try card.insert(db)
            }
            for var other in try GoalRecord.filter(Column("after_goal_id") == old.id).fetchAll(db) {
                other.afterGoalId = record.id
                try other.update(db)
            }
        }
        try note(goal: record.id, "goal.created", ["title": .string(record.title)])
        try note(goal: old.id, "goal.restarted", ["as": .string(record.id), "after": .string(target?.id ?? "")])
        return record.id
    }

    /// "site-check-1a2b3c", then "site-check-1a2b3c-r2": within the 48 characters a goal's name may have.
    private func nextID(_ id: String) throws -> String {
        let base = id.replacing(/-r\d+$/, with: "").prefix(43)
        for number in 2...9_999 where try store.goal("\(base)-r\(number)") == nil { return "\(base)-r\(number)" }
        throw OrchestratorError.reservedGoal(id)
    }
}

extension HQStore {
    /// The goals this one could build on, oldest first: not the demo, not discarded ones, and none that itself waits
    /// for this goal.
    func otherGoals(than goal: GoalRecord) throws -> [GoalRecord] {
        let all = try read { db in try GoalRecord.order(Column("created_at"), Column("rowid")).fetchAll(db) }
        let after = Dictionary(all.map { ($0.id, $0.afterGoalId) }, uniquingKeysWith: { first, _ in first })
        return all.filter { other in
            guard other.id != goal.id, other.id != DemoGoal.id, other.state != .discarded else { return false }
            var next = other.afterGoalId, steps = 0
            while let id = next, steps < all.count {
                if id == goal.id { return false }
                (next, steps) = (after[id] ?? nil, steps + 1)
            }
            return true
        }
    }

    public func goals(after goal: String) throws -> [GoalRecord] {
        try read { db in
            try GoalRecord.filter(Column("after_goal_id") == goal && Column("state") == GoalState.running.rawValue)
                .fetchAll(db)
        }
    }

    /// The goal this one needs: the one it's linked to, one named by its title, or the only one about the same thing.
    /// Nil rather than a guess.
    func awaited(by goal: GoalRecord, words: String) throws -> GoalRecord? {
        let others = try otherGoals(than: goal)
        if let linked = others.first(where: { $0.id == goal.afterGoalId }) { return linked }
        if let named = others.last(where: { words.contains("\u{201C}\(Card.short($0.title))\u{201D}") }) {
            return named
        }
        let text = [goal.title, goal.prompt, words].joined(separator: "\n")
        if let named = others.last(where: { $0.title.count >= 6 && text.localizedCaseInsensitiveContains($0.title) }) {
            return named
        }
        let topics = GoalLinks.topics(text)
        let scores = others.map { ($0, GoalLinks.topics($0.title).intersection(topics).count) }
        guard let best = scores.map(\.1).max(), best >= 2 else { return nil }
        let matches = scores.filter { $0.1 == best }
        return matches.count == 1 ? matches[0].0 : nil
    }

    /// HQ's own Close buttons for a goal, the restart first when it's known what to wait for.
    func closing(_ goal: GoalRecord, words: String = "") throws -> [HQQuestion.Option] {
        Card.closing(after: try awaited(by: goal, words: words))
    }

    /// CEO runs that ended in the same question once more, in this goal and the closed ones it restarts.
    func repeatedRuns(goal: GoalRecord) throws -> RepeatedRuns {
        var chain = [goal]
        while let id = chain.last?.restartOf, !chain.contains(where: { $0.id == id }), let old = try self.goal(id) {
            chain.append(old)
        }
        let ids = chain.map(\.id)
        return try read { db in
            let asked = try QuestionRecord.filter(ids.contains(Column("goal_id"))).order(Column("rowid")).fetchAll(db)
                .filter { TaskPipeline.isTheCEOs($0.question) }
            let runs = try SessionRecord.filter(ids.contains(Column("goal_id")) && Column("purpose") == "meeting")
                .fetchAll(db)
            var found: Set<String> = []
            for cards in Dictionary(grouping: asked, by: { "\($0.goalId)/\($0.taskId)" }).values {
                for (last, next) in zip(cards, cards.dropFirst()) {
                    guard let from = last.answeredAt else { continue }
                    found.formUnion(
                        runs.filter {
                            $0.goalId == next.goalId && $0.taskId == next.taskId && $0.startedAt >= from
                                && $0.startedAt <= next.createdAt
                        }.map(\.id))
                }
            }
            let sum = "input_tokens + output_tokens + cache_write_tokens + cache_read_tokens"
            let tokens = try found.reduce(0) { total, id in
                let used = try Int.fetchOne(
                    db, sql: "SELECT COALESCE(SUM(\(sum)), 0) FROM usage WHERE session_id = ?", arguments: [id])
                return total + (used ?? 0)
            }
            return RepeatedRuns(runs: found.count, tokens: tokens)
        }
    }
}

public struct RepeatedRuns: Sendable, Equatable, Codable {
    public var runs = 0
    public var tokens = 0

    public init(runs: Int = 0, tokens: Int = 0) { (self.runs, self.tokens) = (runs, tokens) }

    var line: String? {
        guard runs > 0 else { return nil }
        return "The CEO asked again what you had already answered: \(runs) \(runs == 1 ? "run" : "runs") and "
            + "\(tokens) tokens that changed nothing."
    }
}

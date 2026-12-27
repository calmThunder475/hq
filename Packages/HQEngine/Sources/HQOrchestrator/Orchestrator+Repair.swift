import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// What HQ put right in one goal that an older version of HQ left half done.
public struct GoalRepair: Sendable, Equatable {
    public var goal: String
    public var title: String
    /// Documents saved now from what the employee handed back then.
    public var saved: [String] = []
    /// Tasks that were marked done without their document, or wrote it without what they were to read.
    public var again: [String] = []
    /// Later tasks that had already tried without those documents: they start afresh.
    public var restarted: [String] = []
}

/// Trial finding 25: a goal keeps the plan, the "done" marks and the cards of the HQ that made them. At launch HQ
/// checks each unfinished goal against today's rules, so a fix reaches the goals that needed it.
extension Orchestrator {
    static let repairedKind = "goal.repaired"
    /// Counted like a new plan by the router: the task starts at its own size again.
    static let restartedKind = "task.restarted"

    func repairOlderGoals() throws -> [GoalRepair] {
        let goals = try store.read { db in try GoalRecord.fetchAll(db) }
            .filter { [.running, .budgetPaused].contains($0.state) && $0.id != DemoGoal.id }
        return try goals.compactMap { goal in
            let repair = try repairDocuments(goal)
            try refreshCards(goal.id)
            return repair
        }
    }

    /// The `docs/` files a finished task promised, of a role that can only save them in the goal's documents folder.
    private func lacking(_ task: PlanTask, _ record: TaskRecord?, in scratch: URL) -> [String] {
        let finds =
            [.review, .test].contains(task.phase)
            && config.staff.cards[task.role]?.permissions.contains(.documents) == true
        guard record?.taskState == .done, config.staff.documentsOnly(task.role) || finds else { return [] }
        let places = [scratch] + (record?.worktree.map { [URL(filePath: $0)] } ?? [])
        return task.doneWhen.compactMap { if case .file(let file) = $0 { file } else { nil } }.filter { file in
            file.hasPrefix("docs/")
                && !places.contains { FileManager.default.fileExists(atPath: $0.appending(path: file).path) }
        }
    }

    private func repairDocuments(_ goal: GoalRecord) throws -> GoalRepair? {
        guard let json = goal.planJson, let plan = try? Self.decoder.decode(Plan.self, from: Data(json.utf8)) else {
            return nil
        }
        let records = Dictionary(uniqueKeysWithValues: try store.tasks(goal: goal.id).map { ($0.id, $0) })
        let scratch = git.paths.scratch.appending(path: goal.id, directoryHint: .isDirectory)
        let before = Dictionary(
            plan.tasks.map { ($0.id, PlanValidator.ancestors(of: $0.id, in: plan)) }, uniquingKeysWith: { $1 })
        let gaps = plan.tasks.compactMap { task -> (task: PlanTask, files: [String])? in
            let files = lacking(task, records[task.id], in: scratch)
            return files.isEmpty ? nil : (task, files)
        }
        guard !gaps.isEmpty else { return nil }
        let empty = Set(gaps.map(\.task.id))
        var repair = GoalRepair(goal: goal.id, title: goal.title)
        for gap in gaps {
            let logs = try logs(goal: goal.id, task: gap.task.id)
            var found = true
            for file in gap.files {
                let only = gap.files.count == 1
                guard let text = logs.lazy.compactMap({ SessionLog.document(file, only: only, in: $0) }).first else {
                    found = false
                    continue
                }
                try save(text, to: scratch.appending(path: file))
                repair.saved.append(file)
            }
            // Written blind: what it was to read wasn't there either.
            let blind = !(before[gap.task.id] ?? []).isDisjoint(with: empty)
            if !found || blind { repair.again.append(gap.task.id) }
        }
        repair.restarted = plan.tasks.map(\.id).filter { id in
            guard let state = records[id]?.taskState, !(before[id] ?? []).isDisjoint(with: empty) else { return false }
            return [.working, .inReview, .asleep, .failed, .blocked(.question), .blocked(.decision)].contains(state)
        }
        try restart(repair)
        return repair
    }

    private func save(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try (store.redactor.redact(text) + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// The task's own runs' logs, newest first.
    private func logs(goal: String, task: String) throws -> [URL] {
        try store.read { db in
            try SessionRecord.filter(
                Column("goal_id") == goal && Column("task_id") == task && Column("purpose") != "meeting"
                    && Column("log_path") != nil
            ).order(Column("rowid").desc).fetchAll(db)
        }.compactMap(\.logPath).map { URL(filePath: $0) }
    }

    /// Puts the tasks back to their start in one write, and closes the cards about what was missing.
    private func restart(_ repair: GoalRepair) throws {
        let now = store.now()
        try store.write { db in
            for id in repair.again + repair.restarted {
                guard var task = try TaskRecord.fetchOne(db, key: ["goal_id": repair.goal, "id": id]) else { continue }
                let mine = Column("goal_id") == repair.goal && Column("task_id") == id
                let cards = try QuestionRecord.filter(mine).order(Column("rowid")).fetchAll(db)
                if repair.again.contains(id) {
                    task.notes = Self.againNote(repair, cards: cards)
                } else {
                    task.notes = nil
                }
                (task.sessionId, task.resumePurpose, task.resumeNote, task.detail) = (nil, nil, nil, nil)
                (task.reviewRound, task.finishedAt, task.wakeAt) = (0, nil, nil)
                task.set(.planned, at: now)
                try task.update(db)
                for var card in cards where card.state == "pending" {
                    (card.state, card.answeredAt) = ("closed", now)
                    try card.update(db)
                }
            }
        }
        for id in repair.again + repair.restarted { try note(goal: repair.goal, task: id, Self.restartedKind, [:]) }
        try note(
            goal: repair.goal, Self.repairedKind,
            [
                "saved": .string(repair.saved.joined(separator: ", ")),
                "again": .string(repair.again.joined(separator: ", ")),
                "restarted": .string(repair.restarted.joined(separator: ", ")),
            ])
    }

    private static func againNote(_ repair: GoalRepair, cards: [QuestionRecord]) -> String {
        var text = "This task ended before without its document, or without the documents it was to read."
        if !repair.saved.isEmpty {
            text +=
                " HQ has since saved: \(repair.saved.joined(separator: ", ")). Start from what is there and finish it."
        }
        let answers = cards.compactMap { card in
            card.answer.map { "- \(card.question.components(separatedBy: "\n").first ?? "") → \($0)" }
        }
        if !answers.isEmpty {
            text += "\nThe owner already answered; don't ask again:\n" + answers.joined(separator: "\n")
        }
        return text
    }

    /// Open cards made by an older HQ get today's buttons: a new plan by the CEO, and no bare second try.
    private func refreshCards(_ goal: String) throws {
        guard config.staff.cards["ceo"] != nil, let record = try store.goal(goal) else { return }
        let closing = try store.closing(record)
        try store.write { db in
            let tasks = Set(try TaskRecord.filter(Column("goal_id") == goal).fetchAll(db).map(\.id))
            let open = try QuestionRecord.filter(Column("goal_id") == goal && Column("state") == "pending").fetchAll(db)
            for var record in open where tasks.contains(record.taskId) {
                let old =
                    (try? JSONDecoder().decode([HQQuestion.Option].self, from: Data(record.optionsJson.utf8))) ?? []
                var card = Card(
                    text: record.question, options: old, recommended: record.recommended,
                    kind: record.kind ?? "technical"
                ).withWorkingClose(closing).withReplan()
                card.text = TaskPipeline.oneQuestion(card.text)
                guard card.options != old || card.text != record.question else { continue }
                card.options.removeAll { $0.label == "Try once more" && $0.detail == "with nothing changed" }
                if !card.options.contains(where: { $0.label == card.recommended }) {
                    card.recommended = Card.replan.label
                }
                record.optionsJson = try card.optionsJSON()
                (record.recommended, record.question) = (card.recommended, card.text)
                try record.update(db)
            }
        }
    }
}

extension SessionLog {
    /// A document that a run could only put in its closing message: the biggest fenced Markdown block there. With
    /// more than one document missing, a block counts only for the file named last before it.
    static func document(_ file: String, only: Bool, in log: URL) -> String? {
        guard let text = closingText(log) else { return nil }
        return markdownBlocks(text).filter { only || $0.after == file }.map(\.body)
            .filter { $0.count >= 80 }.max { $0.count < $1.count }
    }

    struct Block: Equatable {
        /// The `docs/` file named last before the block.
        var after: String?
        var body: String
    }

    /// Fenced blocks marked `markdown` or `md`. A block ends at a fence at least as long as its own, so a document
    /// may hold code blocks of its own.
    static func markdownBlocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var named: String?
        var fence = 0
        var body: [Substring] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let ticks = line.prefix { $0 == "`" }.count
            let rest = line.dropFirst(ticks).trimmingCharacters(in: .whitespaces)
            if fence > 0 {
                if ticks >= fence, rest.isEmpty {
                    let whole = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    blocks.append(Block(after: named, body: whole))
                    (fence, body) = (0, [])
                } else {
                    body.append(line)
                }
            } else if ticks >= 3, ["markdown", "md"].contains(rest) {
                fence = ticks
            } else if let last = PlanValidator.documents(in: String(line)).last {
                named = last
            }
        }
        return blocks
    }
}

import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore

/// A decision meeting (owner changes b, part 8): the CEO's brief, independent positions, up to 3 rounds, and a
/// decision the CEO makes or passes to the owner (plan part 14). Every session is a read-only `meeting` run; only this task waits.
extension TaskPipeline {
    static let meetingRounds = 3
    static let maxAttendees = 5
    static let maxMeetingsPerTask = 2

    /// Holds a meeting on an employee's `decision` question. Nil when the CEO's brief didn't work out, so the question
    /// is answered like any other.
    func holdMeeting(_ task: PlanTask, question: HQQuestion, worktree: URL) async throws -> Step? {
        guard try count("meeting.held", task: task.id) < Self.maxMeetingsPerTask else { return nil }
        let asker = Self.role(task, .work)
        let started = store.now()
        let briefPrompt = Prompts.meetingBrief(
            question: question.question, from: asker, task: task, goal: goal.prompt, roles: config.hiredRoles.sorted())
        guard
            let reply = try await consult("ceo", task, kind: .meetingPosition, prompt: briefPrompt, worktree: worktree),
            var brief = MeetingBrief.find(in: reply)
        else { return nil }
        var attendees = [asker]
        for role in brief.attendees where config.hiredRoles.contains(role) && role != "ceo" {
            if !attendees.contains(role) { attendees.append(role) }
        }
        attendees = Array(attendees.prefix(Self.maxAttendees))
        guard attendees.count >= 2 else { return nil }
        brief.attendees = attendees
        var meeting = MeetingLog(brief: brief, started: started, file: try transcriptFile(task.id))
        try opens(meeting, task.id)
        try await positions(&meeting, task, worktree: worktree)
        try await discuss(&meeting, task, worktree: worktree)
        let card = try await decisionCard(meeting, task, worktree: worktree)
        return try close(task, question: question, meeting: meeting, card: card)
    }

    /// The owner sent a decision card back with a question: the same people take one more round, from the same notes, and
    /// the owner gets the new card. Nil when there is nothing to go on from; the asker then reads the question itself.
    func anotherRound(_ task: PlanTask, _ record: TaskRecord, worktree: URL) async throws -> Step? {
        let start = Orchestrator.ownerAnswered + Card.anotherRound + ": "
        guard let note = record.resumeNote, note.hasPrefix(start), let last = try lastMeeting(task.id) else {
            return nil
        }
        var meeting = last
        try addNote(String(note.dropFirst(start.count)), task: task.id)
        try opens(meeting, task.id)
        _ = try await round(&meeting, task, worktree: worktree)
        let card = try await decisionCard(meeting, task, worktree: worktree)
        let question = HQQuestion(question: meeting.brief.question, options: meeting.brief.options ?? [])
        return try close(task, question: question, meeting: meeting, card: card)
    }

    private func addNote(_ text: String, task: String) throws {
        // Asked once, also when HQ was quit during the round.
        guard try !ownerNotes(task).contains(text) else { return }
        try event(task, "meeting.note", ["text": .string(text)])
    }

    /// This task's last meeting, with everything said in it.
    private func lastMeeting(_ task: String) throws -> MeetingLog? {
        let start = try store.read { db in
            try EventRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task && Column("kind") == "meeting.started"
            ).order(Column("seq").desc).fetchOne(db)
        }
        guard
            let words = start.flatMap({ try? JSONDecoder().decode([String: String].self, from: Data($0.payload.utf8)) }
            ),
            let brief = words["brief"].flatMap({ try? JSONDecoder().decode(MeetingBrief.self, from: Data($0.utf8)) }),
            let file = words["transcript"].map({ URL(filePath: $0) }),
            let text = try? String(contentsOf: file, encoding: .utf8), let body = text.range(of: "\n\n")
        else { return nil }
        var meeting = MeetingLog(brief: brief, started: store.now(), file: file)
        meeting.lines = [String(text[body.upperBound...]).trimmingCharacters(in: .newlines)]
        meeting.rounds = text.components(separatedBy: "\n## Round ").count - 1
        meeting.notesSeen = try ownerNotes(task).count
        meeting.isForOwner = true
        return meeting
    }

    private func opens(_ meeting: MeetingLog, _ task: String) throws {
        try keep(meeting)
        try event(
            task, "meeting.started",
            [
                "attendees": .string(meeting.brief.attendees.joined(separator: ", ")),
                "transcript": .string(meeting.file.path), "question": .string(meeting.brief.question),
                "brief": .string(String(bytes: try JSONEncoder().encode(meeting.brief), encoding: .utf8) ?? ""),
            ])
    }

    private func decisionCard(_ meeting: MeetingLog, _ task: PlanTask, worktree: URL) async throws -> DecisionCard? {
        guard !meeting.budgetHit else { return nil }
        let prompt = Prompts.decisionCard(meeting.brief, transcript: meeting.transcript)
        return try await consult("ceo", task, kind: .decisionCard, prompt: prompt, worktree: worktree)
            .flatMap(DecisionCard.find)
    }

    struct MeetingLog {
        var brief: MeetingBrief
        var started: Date
        /// Written as the meeting goes on, so the owner can read along.
        var file: URL
        var lines: [String] = []
        var rounds = 0
        var notesSeen = 0
        var budgetHit = false
        /// The owner asked for this round, so the call stays theirs.
        var isForOwner = false

        init(brief: MeetingBrief, started: Date, file: URL) {
            self.brief = brief
            self.started = started
            self.file = file
            lines = ["## Brief", brief.text, "Attendees: \(brief.attendees.joined(separator: ", "))"]
        }

        var transcript: String { lines.joined(separator: "\n\n") }

        /// What the next round reads: the last round and the positions in full, only the gist of rounds before.
        var recent: String {
            guard let last = lines.dropLast().lastIndex(where: { $0.hasPrefix("## Round") }),
                let first = lines.firstIndex(where: { $0.hasPrefix("## Round") }), first < last
            else { return transcript }
            return lines.enumerated().map { index, line in
                (first..<last).contains(index) ? Condense.log(line, limit: Condense.earlierRoundLimit) : line
            }.joined(separator: "\n\n")
        }
    }

    /// Each attendee's position, written in its own session from the brief alone.
    func positions(_ meeting: inout MeetingLog, _ task: PlanTask, worktree: URL) async throws {
        meeting.lines.append("## Positions")
        for role in meeting.brief.attendees {
            if try overBudget(task.id, since: meeting.started) {
                meeting.budgetHit = true
                return
            }
            let text = try await consult(
                role, task, kind: .meetingPosition, prompt: Prompts.position(meeting.brief, role: role),
                worktree: worktree)
            meeting.lines.append("### \(role)\n\(text ?? "(no position: the run didn't finish)")")
            try keep(meeting)
        }
    }

    /// Up to 3 rounds; it ends early when nobody changed their mind and the owner added nothing.
    func discuss(_ meeting: inout MeetingLog, _ task: PlanTask, worktree: URL) async throws {
        while !meeting.budgetHit, meeting.rounds < Self.meetingRounds {
            let changed = try await round(&meeting, task, worktree: worktree)
            if !changed, try ownerNotes(task.id).count == meeting.notesSeen { return }
        }
    }

    /// One round, in which every attendee speaks once. True when someone changed their mind.
    func round(_ meeting: inout MeetingLog, _ task: PlanTask, worktree: URL) async throws -> Bool {
        meeting.rounds += 1
        meeting.lines.append("## Round \(meeting.rounds)")
        let notes = try ownerNotes(task.id)
        if notes.count > meeting.notesSeen {
            meeting.lines.append("### The owner adds\n" + notes[meeting.notesSeen...].joined(separator: "\n"))
            meeting.notesSeen = notes.count
        }
        let sofar = config.router == nil ? meeting.transcript : meeting.recent
        var changed = false
        for role in meeting.brief.attendees {
            if try overBudget(task.id, since: meeting.started) {
                meeting.budgetHit = true
                return changed
            }
            let prompt = Prompts.meetingRound(meeting.brief, role: role, round: meeting.rounds, transcript: sofar)
            let text =
                try await consult(role, task, kind: .meetingPosition, prompt: prompt, worktree: worktree)
                ?? "(no reply)"
            if RoundBlock.find(in: text)?.changed == true { changed = true }
            meeting.lines.append("### \(role)\n\(text)")
            try keep(meeting)
        }
        return changed
    }

    /// The owner's notes for this task's meeting, oldest first.
    func ownerNotes(_ task: String) throws -> [String] {
        try store.read { db in
            try EventRecord.filter(
                Column("goal_id") == goal.id && Column("task_id") == task && Column("kind") == "meeting.note"
            ).order(Column("seq")).fetchAll(db)
        }.compactMap { (try? JSONDecoder().decode([String: String].self, from: Data($0.payload.utf8)))?["text"] }
    }

    func overBudget(_ task: String, since: Date) throws -> Bool {
        let used = try store.read { db in
            try Int.fetchOne(
                db,
                sql: """
                    SELECT COALESCE(SUM(
                        u.input_tokens + u.output_tokens + u.cache_write_tokens + u.cache_read_tokens), 0)
                    FROM usage u JOIN sessions s ON s.id = u.session_id
                    WHERE s.goal_id = ? AND s.task_id = ? AND s.purpose = 'meeting' AND s.started_at >= ?
                    """, arguments: [goal.id, task, since])
        }
        return (used ?? 0) >= (try store.setting(Int.self, Orchestrator.meetingBudgetKey) ?? config.meetingTokenBudget)
    }

    private func transcriptFile(_ task: String) throws -> URL {
        let number = try count("meeting.held", task: task) + 1
        let folder = store.paths.dataRoot.appending(path: "meetings", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "\(goal.id)-\(task)-\(number).md")
    }

    private func keep(_ meeting: MeetingLog) throws {
        let heading = "# Decision meeting: \(meeting.brief.question)\n\n"
        try store.redactor.redact(heading + meeting.transcript + "\n").write(
            to: meeting.file, atomically: true, encoding: .utf8)
    }

    /// The CEO's decision, or the card in the Inbox with the task blocked on it.
    func close(_ task: PlanTask, question: HQQuestion, meeting: MeetingLog, card: DecisionCard?) throws -> Step {
        try keep(meeting)
        var summary = card?.summary ?? meeting.brief.question
        if let disagreements = card?.disagreements, !disagreements.isEmpty {
            summary += "\n\nStill disputed: \(disagreements)"
        }
        if meeting.budgetHit {
            summary += "\n\nThe meeting ran out of its usage budget; what was said so far is in the transcript."
        } else if card == nil {
            summary += "\n\nThe CEO's decision card couldn't be read; the transcript has the whole meeting."
        }
        let screened = OptionScreen.screen(
            card?.options ?? meeting.brief.options ?? question.options, recommended: card?.recommended)
        if !screened.removed.isEmpty {
            try event(
                task.id, "question.options_removed", ["labels": .string(screened.removed.joined(separator: ", "))])
        }
        let text = summary + (screened.removed.isEmpty ? "" : OptionScreen.note(screened.removed))
        try event(
            task.id, "meeting.held",
            [
                "transcript": .string(meeting.file.path), "rounds": .number(Double(meeting.rounds)),
                "attendees": .string(meeting.brief.attendees.joined(separator: ", ")),
                "budget_hit": .bool(meeting.budgetHit),
            ])
        let inbox = Card(
            text: text, options: screened.options, recommended: nil, kind: "decision"
        ).recommending(meeting.budgetHit ? nil : screened.recommended)
        if let made = try madeByCEO(task, meeting, card, inbox) {
            let note = "The CEO decided after the meeting: \(made.choice)"
            try decide(task, made, card: inbox, reason: .decision) {
                $0.resumePurpose = RunPurpose.work.rawValue
                $0.resumeNote = note
            }
            return .resumeWork
        }
        try block(task.id, .decision, resumePurpose: .work, detail: nil, card: inbox)
        return .stop
    }

    /// The CEO's call after a meeting, when it is the CEO's to make: it named a rule, the options are close, and none of
    /// it is the owner's.
    private func madeByCEO(_ task: PlanTask, _ meeting: MeetingLog, _ card: DecisionCard?, _ inbox: Card) throws
        -> DecisionRecord?
    {
        guard !meeting.budgetHit, !meeting.isForOwner, let card, let choice = card.recommended, !choice.isEmpty else {
            return nil
        }
        let rights = try store.decisionRights()
        let words = [inbox.words, choice, meeting.brief.question].joined(separator: "\n")
        guard rights.ceoDecides(.meeting, about: card.summary ?? meeting.brief.question),
            Self.ownersTopic(in: words) == nil
        else { return nil }
        let sure = card.differ != true && card.rule?.isEmpty == false
        guard sure || rights.ceoDecides(.unsure) else { return nil }
        let picked = card.options.first { $0.label == choice }
        return decision(
            sure ? .meeting : .unsure, task, card.summary ?? meeting.brief.question,
            options: card.options.map { "\($0.label): \($0.detail ?? "")" },
            choice: picked?.detail.map { "\(choice): \($0)" } ?? choice, why: card.why ?? "",
            rule: card.rule ?? "You let the CEO decide what it is unsure about")
    }
}

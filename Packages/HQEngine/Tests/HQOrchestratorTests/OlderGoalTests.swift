import Foundation
import GRDB
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Trial finding 25: the owner's goal as it stood on 24 December (database
/// v8). The research is only in t1's closing message, t2's brief was written without it, both are marked done, and
/// the writer has been sent round five times.
@Suite("Goals an older HQ left half done")
struct OlderGoalTests {
    static let research = """
        # Research: Lamps A, B and C

        | ID | Topic | Fact | Source URL | Date checked |
        |---|---|---|---|---|
        | A-1 | Price | Costs 20. | https://example.com/lamp-a | 2026-12-23 |

        ```
        a code block of its own
        ```

        ## Not confirmed

        The battery life of lamp B.
        """
    static let brief = """
        # Brief: compare Lamps A, B and C

        Fact IDs are pending because `docs/research.md` was missing when this was written.
        The owner chose option A: one overall pick.
        """
    static let researchReply = """
        **`docs/research.md` was not saved**: writes were denied by permission settings. The full file is below.

        ````markdown
        \(research)
        ````

        I looked at it first in `docs/other.md`.
        """
    static let briefReply = "The task isn't done.\n\n## Text for `docs/brief.md`\n\n```markdown\n\(brief)\n```\n\nBye."
    static let oldQuestion =
        "The content-writer says \"Write the draft\" is beyond it. HQ has no bigger model to try: docs/research.md "
        + "doesn't exist and this session has no web access."

    static func log(_ paths: HQPaths, _ task: String, _ text: String, at now: Date) throws -> SessionRecord {
        let id = "s-g1-\(task)-1"
        let url = SessionLog.url(paths, goal: "g1", session: id)
        let event = AgentEvent.result(
            RunResult(subtype: "success", isError: false, text: text, usage: .zero, numTurns: 1))
        let payload = String(bytes: try JSONEncoder().encode(event), encoding: .utf8) ?? ""
        try SessionLog.append(RunExecutor.agentEventKind, payload: payload, at: now, to: url, redactor: Redactor())
        var record = SessionRecord(
            id: id, goalId: "g1", taskId: task, purpose: "work", attempt: 1, resumed: false, startedAt: now)
        (record.logPath, record.state, record.cliSessionId) = (url.path, "ended", "cli-\(task)")
        return record
    }

    /// `replies`: what t1 and t2 handed back then.
    static func world(plan: Plan = NotesGoal.plan, replies: [String: String] = ["t1": researchReply, "t2": briefReply])
        throws -> World
    {
        try World { paths in
            let clock = ImmediateClock()
            let now = clock.now()
            let store = try HQStore.open(
                paths: paths, clock: clock, migrations: Array(Schema.migrations().prefix(8)))
            let git = HQGit(paths: paths, redactor: Redactor())
            let repo = try git.prepare(goal: "g1", kind: .none, source: nil, workRepo: nil)
            var goal = GoalRecord(
                id: "g1", title: "Compare", prompt: "Compare three lamps.", workspaceKind: .none, state: .running,
                createdAt: now, updatedAt: now)
            goal.planJson = String(bytes: try JSONEncoder().encode(plan), encoding: .utf8)
            goal.repoJson = String(bytes: try JSONEncoder().encode(repo), encoding: .utf8)
            var tasks = plan.tasks.map { TaskRecord(goalId: "g1", task: $0, at: now) }
            for index in 0..<3 {
                tasks[index].worktree = try git.addWorktree(repo, task: tasks[index].id).path
                tasks[index].branch = repo.taskBranch(tasks[index].id)
                tasks[index].attempt = index == 2 ? 5 : 1
                tasks[index].sessionId = "cli-\(tasks[index].id)"
                tasks[index].set(index == 2 ? .blocked(.question) : .done, at: now)
            }
            (tasks[2].reviewRound, tasks[2].resumePurpose) = (2, "work")
            let logs = try replies.sorted { $0.key < $1.key }.map { try log(paths, $0.key, $0.value, at: now) }
            let (goalRow, rows) = (goal, tasks)
            try store.write { db in
                try goalRow.insertIntoOlder(db)
                for task in rows { try task.insertIntoOlder(db) }
                for task in plan.tasks {
                    for after in task.dependsOn {
                        try TaskEdgeRecord(goalId: "g1", taskId: task.id, afterTaskId: after, kind: "depends").insert(
                            db)
                    }
                }
                for log in logs { try log.insertIntoOlder(db) }
                var asked = QuestionRecord(
                    id: "q-g1-t2-1", sessionId: "", goalId: "g1", taskId: "t2", question: "How to frame it?",
                    optionsJson: "[]", recommended: "A", kind: "product", createdAt: now)
                (asked.state, asked.answer, asked.answeredAt) = ("answered", "A: one overall pick", now)
                try asked.insert(db)
                try QuestionRecord(
                    id: "q-g1-t3-1", sessionId: "", goalId: "g1", taskId: "t3", question: oldQuestion,
                    optionsJson: #"[{"detail":"with nothing changed","label":"Try once more"}]"#, recommended: nil,
                    kind: "technical", createdAt: now
                ).insert(db)
            }
            try store.append(
                EventRecord(
                    timestamp: now, kind: ModelRouter.stepUpKind, payload: #"{"to":"large","why":"it got stuck"}"#,
                    goalId: "g1", taskId: "t3"))
        }
    }

    func start(_ desk: Desk, router: Bool = true) -> Orchestrator {
        var config = NotesGoal.config(desk.world, router: router)
        config.asksAboutWeb = true
        return desk.world.orchestrator(desk, config: config)
    }

    func text(_ desk: Desk, _ file: String) -> String? {
        try? String(contentsOf: desk.world.paths.scratch.appending(path: "g1/\(file)"), encoding: .utf8)
    }

    func open(_ desk: Desk) throws -> [QuestionRecord] {
        try desk.world.store.read {
            try QuestionRecord.filter(Column("state") == "pending").order(Column("rowid")).fetchAll($0)
        }
    }

    @Test func theTrialsGoalEndsWithTheResearchSavedAndTheWritersDraft() async throws {
        let desk = Desk(try Self.world()) { desk, request in
            if request.task == "t3" { desk.save("docs/draft.md", "The draft. https://example.com/lamp-a") }
            if request.task == "t2" { desk.save("docs/brief.md", "The brief, with A-1.") }
            return ["t2", "t3"].contains(request.task) && request.purpose == .work
                ? "Finished." : NotesGoal.done(desk, request)
        }
        let orchestrator = start(desk)
        let report = try await orchestrator.recover()
        #expect(
            report.repaired == [
                GoalRepair(
                    goal: "g1", title: "Compare", saved: ["docs/research.md", "docs/brief.md"], again: ["t2"],
                    restarted: ["t3"])
            ])
        #expect(text(desk, "docs/research.md") == Self.research + "\n", "the whole document, its code block too")
        #expect(text(desk, "docs/brief.md") == Self.brief + "\n")
        #expect(try open(desk).isEmpty, "the card about the missing research is gone")

        #expect(try await orchestrator.advance("g1") == .waiting([:]))
        #expect(desk.sent("t1").isEmpty, "the research isn't bought twice")
        let brief = try #require(desk.sent("t2").first)
        #expect(brief.resume == nil && brief.prompt.contains("How to frame it? → A: one overall pick"))
        let writer = try #require(desk.sent("t3").first)
        #expect(desk.sent("t3").count == 1 && writer.resume == nil)
        #expect(writer.prompt.contains("g1/docs/research.md`") && writer.prompt.contains("g1/docs/brief.md`"))
        #expect(writer.route?.tier == .medium, "not on Large any more")
        #expect(text(desk, "docs/draft.md") == "The draft. https://example.com/lamp-a")
        #expect(try desk.world.task("g1", "t3").taskState == .done)

        // The fact-check needs the web: asked once, while the rest went on.
        let web = try #require(try open(desk).first)
        #expect(try open(desk).count == 1 && web.kind == "web" && web.question.contains("Task t5 (market researcher)"))
        #expect(desk.sent("t5").isEmpty && !desk.sent("t4", .review).isEmpty)
        try await orchestrator.answerQuestion(web.id, answer: "Yes, for this goal")
        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("not finished"); return }
        #expect(try await start(desk).recover().repaired.isEmpty, "nothing left to put right")
    }

    @Test func researchThatIsNowhereIsDoneAgain() async throws {
        let desk = Desk(try Self.world(replies: ["t1": "It was refused.", "t2": "No."])) { NotesGoal.done($0, $1) }
        let orchestrator = start(desk)
        let repair = try #require(try await orchestrator.recover().repaired.first)
        #expect(repair.saved.isEmpty && repair.again == ["t1", "t2"] && repair.restarted == ["t3"])
        #expect(try await orchestrator.advance("g1") == .waiting([:]))
        #expect(desk.sent.prefix(3).map(\.task) == ["t1", "t2", "t3"])
    }

    @Test func aGoalWithItsDocumentsKeepsItsStateAndItsCardGetsTodaysButtons() async throws {
        let desk = Desk(try Self.world()) { NotesGoal.done($0, $1) }
        desk.save("docs/research.md")
        desk.save("docs/brief.md")
        #expect(try await start(desk).recover().repaired.isEmpty)
        #expect(try desk.world.task("g1", "t3").taskState == .blocked(.question))
        let card = try #require(try open(desk).first)
        let options = try JSONDecoder().decode([HQQuestion.Option].self, from: Data(card.optionsJson.utf8))
        #expect(options == [Card.replan] && card.recommended == Card.replan.label)
    }

    /// The card the owner had open on 24 December, 10:03: the CEO's own options, which said nothing to the writer.
    @Test func anAnswerToTheCEOsQuestionGoesToTheCEO() async throws {
        let desk = Desk(try Self.world()) { desk, request in
            request.purpose == .meeting
                ? ReplanTests.change(ReplanTests.researchFirst) : ReplanTests.employee(desk, request)
        }
        desk.save("docs/research.md")
        desk.save("docs/brief.md")
        try desk.world.store.write { db in
            try db.execute(sql: "UPDATE questions SET question = 'The CEO asks: How to go on?' WHERE task_id = 't3'")
        }
        let orchestrator = start(desk)
        try await orchestrator.recover()
        try await orchestrator.answerQuestion("q-g1-t3-1", answer: "Close t3 and create a new task: with the web")
        _ = try await orchestrator.advance("g1")
        #expect(desk.sent("t3").count == 1 && desk.sent("t3-facts").count == 1)
        #expect(desk.sent("t3", .meeting).first?.prompt.contains("Close t3 and create a new task") == true)
    }

    /// A plan from before the checker: the writer was to search the web. The CEO changes it before the run.
    @Test func aPlanOlderThanTheCheckerIsCheckedBeforeTheTaskRuns() async throws {
        var old = NotesGoal.plan
        old.tasks[3].role = "content-writer"
        old.tasks[3].instructions = "Search the web for reviews. Write docs/review.md."
        let plan = old
        let desk = Desk(try Self.world(plan: plan)) { desk, request in
            guard request.purpose == .meeting else { return NotesGoal.done(desk, request) }
            var fixed = NotesGoal.plan.tasks[3]
            fixed.instructions = "Review docs/draft.md in docs/review.md."
            return ReplanTests.change([fixed])
        }
        let orchestrator = start(desk)
        try await orchestrator.recover()
        _ = try await orchestrator.advance("g1")
        #expect(desk.sent("t4", .meeting).first?.prompt.contains("this role has no web access") == true)
        #expect(desk.sent("t4", .review).count == 1)
    }

    @Test func aNoKeepsTheGoalOffTheWebAndTheCEOPlansAroundIt() async throws {
        let desk = Desk(try Self.world()) { desk, request in
            guard request.purpose == .meeting else { return NotesGoal.done(desk, request) }
            var fixed = NotesGoal.plan.tasks[4]
            fixed.instructions = "Compare docs/draft.md with docs/research.md. Write docs/check.md."
            return ReplanTests.change([fixed])
        }
        let orchestrator = start(desk)
        try await orchestrator.recover()
        _ = try await orchestrator.advance("g1")
        try await orchestrator.answerQuestion(try #require(try open(desk).first?.id), answer: "No")
        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("not finished"); return }
        let check = try #require(desk.sent("t5", .qa).first)
        #expect(check.limits?.tools.contains("WebSearch") == false && !check.prompt.contains("live source pages"))
        #expect(desk.sent("t5", .meeting).first?.prompt.contains("The owner said about using the web: No") == true)
    }

    @Test func everyGoalAsksOnceUntilTheOwnerSaysAlways() async throws {
        let desk = Desk(try World()) { NotesGoal.done($0, $1) }
        let orchestrator = start(desk, router: false)
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three lamps.", kind: .none)
        _ = try await orchestrator.advance("g1")
        let card = try #require(try open(desk).first)
        try await orchestrator.answerQuestion(card.id, answer: Card.webAlways)
        #expect(orchestrator.webAlwaysAllowed())
        try await orchestrator.createGoal(id: "g2", title: "Compare", prompt: "Compare three lamps.", kind: .none)
        _ = try await orchestrator.advance("g2")
        #expect(try desk.world.store.webCard(goal: "g2") == nil)
    }

    @Test func blocksOfTwoDocumentsGoToTheirOwnFiles() {
        let text = "`docs/a.md`:\n```md\nA\n```\nand docs/b.md\n````markdown\nB\n```swift\nx\n```\n````\n```\nno\n```"
        #expect(
            SessionLog.markdownBlocks(text) == [
                .init(after: "docs/a.md", body: "A"), .init(after: "docs/b.md", body: "B\n```swift\nx\n```"),
            ])
    }
}

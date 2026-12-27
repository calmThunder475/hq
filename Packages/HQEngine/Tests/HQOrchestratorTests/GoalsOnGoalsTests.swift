import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Trial finding 28: a goal that builds on another waits for it and starts from its files, the CEO never asks twice,
/// and closing and restarting is one click.
@Suite("Goals that build on goals")
struct GoalsOnGoalsTests {
    static let hunt = "Website check (run this after goal 1 is finished)"
    static let huntPrompt = "Find and fix the bugs in the coffee shop website from goal 1."

    /// "g1" is the website and "g2" the website check, planned with `link` as its `after_goal`.
    static func desk(link: String?, _ reply: @escaping @Sendable (Desk, RunRequest) -> String? = { _, _ in nil }) throws
        -> Desk
    {
        Desk(try World()) { desk, request in
            if request.purpose == .plan {
                var plan = NotesGoal.plan
                plan.afterGoal = request.goal == "g1" ? nil : link
                return Desk.plan(plan)
            }
            return reply(desk, request) ?? work(desk, request)
        }
    }

    static func work(_ desk: Desk, _ request: RunRequest) -> String {
        if let file = NotesGoal.plan.tasks.first(where: { $0.id == request.task })?.touches.first, request.goal != "g1",
            file != "docs/final.md"
        {
            let place = desk.world.paths.scratch.appending(path: "\(request.goal)/\(file)")
            try? FileManager.default.createDirectory(
                at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? "Words. https://example.com".write(to: place, atomically: true, encoding: .utf8)
        }
        return NotesGoal.done(desk, request)
    }

    static func start(_ desk: Desk) async throws -> Orchestrator {
        let orchestrator = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world, router: true))
        try await orchestrator.createGoal(
            id: "g1", title: "Coffee shop website", prompt: "Make a website for a coffee shop.", kind: .none)
        try await desk.world.clock.sleep(for: .seconds(1))
        try await orchestrator.createGoal(id: "g2", title: hunt, prompt: huntPrompt, kind: .none)
        return orchestrator
    }

    func cards(_ desk: Desk, _ goal: String = "g2") throws -> [QuestionRecord] {
        try desk.world.store.read {
            try QuestionRecord.filter(Column("goal_id") == goal).order(Column("rowid")).fetchAll($0)
        }
    }

    func options(_ card: QuestionRecord) throws -> [String] {
        try JSONDecoder().decode([HQQuestion.Option].self, from: Data(card.optionsJson.utf8)).map(\.label)
    }

    @Test func aLinkedGoalWaitsAndThenStartsFromTheMergedFiles() async throws {
        let desk = try Self.desk(link: "g1")
        let orchestrator = try await Self.start(desk)
        #expect(try await orchestrator.advance("g2") == .waitingForGoal("g1"))
        let planned = desk.sent.count
        #expect(desk.sent.allSatisfy { $0.purpose == .plan }, "only the plan is made")
        #expect(desk.sent.first?.prompt.contains("- g1: \u{201C}Coffee shop website\u{201D} (not merged yet)") == true)
        #expect(try await orchestrator.advance("g2") == .waitingForGoal("g1") && desk.sent.count == planned)

        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("g1"); return }
        #expect(try await orchestrator.advance("g2") == .waitingForGoal("g1"), "finished isn't merged")
        try await orchestrator.merge(goal: "g1")
        guard case .readyToMerge(let report) = try await orchestrator.advance("g2") else { Issue.record("g2"); return }
        let first = try #require(desk.sent.first { $0.goal == "g2" && $0.task == "t1" })
        #expect(first.workingDirectory.path.contains("g2"))
        let repo = desk.world.paths.work.appending(path: "g2")
        #expect(FileManager.default.fileExists(atPath: repo.appending(path: "docs/final.md").path))
        #expect(try desk.world.git.git.run(["remote"], in: repo).output.isEmpty, "no way back to goal 1's repo")
        #expect(report.files.isEmpty, "the first goal's files don't count as this one's changes")
    }

    @Test func aPlanThatDoesNotSayWhichGoalItNeedsIsSentBack() throws {
        var context = SetUpToFailTests.context
        context.otherGoals = ["g1"]
        context.namesAGoal = true
        func paths(_ link: String?) -> [String] {
            var plan = NotesGoal.plan
            plan.afterGoal = link
            guard case .failure(let found) = PlanValidator.validate(plan, context: context) else { return [] }
            return found.issues.map(\.path)
        }
        #expect(paths(nil) == ["after_goal"] && paths("g9") == ["after_goal"])
        #expect(paths("g1").isEmpty && paths(GoalLinks.none).isEmpty)
        context.namesAGoal = false
        #expect(paths(nil).isEmpty)
        #expect(GoalLinks.namesAGoal(Self.hunt) && GoalLinks.namesAGoal("Use the site from the last goal"))
        #expect(!GoalLinks.namesAGoal("My goal is a website with 3 pages"))
    }

    /// The trial's case: not linked, nothing to review. No CEO run; one click closes it and restarts it later.
    @Test func missingWorkOfAnotherGoalIsOneClick() async throws {
        let desk = try Self.desk(link: "none") { _, request in
            guard request.goal == "g2", request.task == "t1", request.purpose == .work else { return nil }
            return ReplanTests.beyond("The goal 1 website isn't in this worktree.", cause: "inputs")
        }
        let orchestrator = try await Self.start(desk)
        guard case .waiting = try await orchestrator.advance("g2") else { Issue.record("not waiting"); return }
        #expect(desk.sent("t1", .meeting).isEmpty, "HQ knows what to do, so the CEO isn't asked")
        let card = try #require(try cards(desk).first)
        let labels = try options(card)
        #expect(
            labels.prefix(2) == [
                "Close this goal and restart it when \u{201C}Coffee shop website\u{201D} is merged", "Close this goal",
            ])
        #expect(card.recommended == labels[0])

        let closed = try #require(try await orchestrator.close(answering: card.id, labels[0]))
        let next = try #require(closed.restartedAs)
        #expect(next == "g2-r2")
        let store = desk.world.store
        #expect(try store.goal("g2")?.state == .discarded && cards(desk).first?.answer == labels[0])
        let again = try #require(try store.goal(next))
        #expect(again.afterGoalId == "g1" && again.restartOf == "g2" && again.title == Self.hunt)
        #expect(try store.tasks(goal: next).map(\.id).sorted() == NotesGoal.plan.tasks.map(\.id).sorted())
        #expect(try await orchestrator.predecessors(next)["t2"] == ["t1"])
        let runs = desk.sent.count
        #expect(try await orchestrator.advance(next) == .waitingForGoal("g1") && desk.sent.count == runs)
        await #expect(throws: OrchestratorError.self) { try await orchestrator.close(answering: card.id, labels[0]) }
    }

    /// The three questions in the owner's screenshot are one question.
    @Test func theCEOsQuestionsInTheTrialAreTheSameOne() {
        let asked = [
            """
            Re-planning can't fix this task: the goal 1 website isn't in this goal's worktree, so any role would find \
            nothing to review. Will you close this goal now and start it again once goal 1's website is on the \
            project's main branch? A re-plan can't close a goal, so that step is yours. Nothing has been changed, and \
            t1 to t4 would end as not done.
            """,
            """
            You already decided to close this goal and restart it later. I can't close a goal from a re-plan, so \
            please close this one yourself. t1 to t4 will not have been done, and nothing was changed. Is that still \
            what you want?
            """,
            """
            The coffee shop website from goal 1 still isn't in this goal's worktree, so there is nothing to review. \
            You already chose to finish goal 1 and then restart this goal. Can this run be closed now, with no review \
            done?
            """,
        ]
        #expect(GoalLinks.isSame(asked[0], asked[1]) && GoalLinks.isSame(asked[0], asked[2]))
        #expect(!GoalLinks.isSame(asked[0], "Should the menu page show prices in dollars or euros?"))
        let grown = asked.reversed().map { TaskPipeline.ceoAsks + $0 }.joined(separator: "\n\n") + "\n\nNo website."
        #expect(TaskPipeline.reason(grown) == "No website.")
        #expect(TaskPipeline.oneQuestion(grown) == "\(TaskPipeline.ceoAsks)\(asked[2])\n\nNo website.")
    }

    @Test func theCEONeverAsksWhatTheOwnerAnswered() async throws {
        let ask = { @Sendable (words: String) in
            "```hq-replan\n{\"decision\": \"owner\", \"question\": \"\(words)\"}\n```"
        }
        let desk = try Self.desk(link: "none") { _, request in
            guard request.goal == "g1", request.task == "t3" else { return nil }
            if request.purpose == .meeting {
                return !request.prompt.contains("The owner has already answered")
                    ? ask("Should the draft wait for the missing price list?")
                    : ask("The price list is still missing. Should the draft wait for it?")
            }
            return ReplanTests.beyond("there is no price list", cause: "inputs")
        }
        let orchestrator = try await Self.start(desk)
        _ = try await orchestrator.advance("g1")
        let first = try #require(try cards(desk, "g1").first)
        #expect(first.question.hasPrefix("The CEO asks: Should the draft wait"))
        try await desk.world.clock.sleep(for: .seconds(5))
        try await orchestrator.answerQuestion(first.id, answer: "No, write it without prices.")
        _ = try await orchestrator.advance("g1")
        let second = try #require(desk.sent("t3", .meeting).last?.prompt)
        #expect(second.contains("they answered: No, write it without prices."))
        let last = try #require(try cards(desk, "g1").last)
        #expect(last.state == "pending" && last.question.hasPrefix(TaskPipeline.couldNot))
        #expect(!last.question.contains("The CEO asks") && last.question.contains("there is no price list"))
        let goal = try #require(try desk.world.store.goal("g1"))
        #expect(try desk.world.store.repeatedRuns(goal: goal).runs == 2)
    }

    @Test func aRepeatedQuestionIsCountedInTheReport() {
        #expect(RepeatedRuns().line == nil)
        #expect(RepeatedRuns(runs: 2, tokens: 900).line?.contains("2 runs and 900 tokens") == true)
    }

    @Test func aDiscardedGoalAsksWhatToDoWithTheOneThatWaits() async throws {
        let desk = try Self.desk(link: "g1")
        let orchestrator = try await Self.start(desk)
        _ = try await orchestrator.advance("g2")
        try await orchestrator.discard(goal: "g1")
        #expect(try await orchestrator.advance("g2") == .waitingForGoal("g1"))
        _ = try await orchestrator.advance("g2")
        let card = try #require(try cards(desk).first)
        #expect(try cards(desk).count == 1 && card.kind == Card.afterKind)
        #expect(try await orchestrator.close(answering: card.id, "Start it without that goal") == nil)
        try await orchestrator.answerQuestion(card.id, answer: "Start it without that goal")
        guard case .readyToMerge = try await orchestrator.advance("g2") else { Issue.record("not done"); return }
    }

    /// The card as it waits in the owner's Inbox now, after the update: one question, and buttons that work.
    @Test func anOldCardGetsOneQuestionAndButtonsThatWork() async throws {
        let desk = try Self.desk(link: "none") { _, request in
            guard request.goal == "g2", request.task == "t1", request.purpose == .work else { return nil }
            return ReplanTests.beyond("The goal 1 website isn't here.", cause: "inputs")
        }
        let orchestrator = try await Self.start(desk)
        _ = try await orchestrator.advance("g2")
        try desk.world.store.write { db in
            guard var card = try QuestionRecord.filter(Column("goal_id") == "g2").fetchOne(db) else { return }
            card.question = "The CEO asks: Still close it?\n\nThe CEO asks: Close it?\n\nNo website."
            card.optionsJson = try Card(
                text: "",
                options: [
                    .init(label: "Close this goal and restart it later", detail: "You close this goal."),
                    .init(label: "Keep this goal open and wait"),
                ], kind: "stuck"
            ).optionsJSON()
            card.recommended = "Close this goal and restart it later"
            try card.update(db)
        }
        try await orchestrator.recover()
        let card = try #require(try cards(desk).first)
        let labels = try options(card)
        #expect(card.question == "The CEO asks: Still close it?\n\nNo website.")
        #expect(labels[0].hasPrefix("Close this goal and restart it when") && card.recommended == labels[0])
        #expect(labels.contains("Keep this goal open and wait") && !labels.contains { $0.hasSuffix("later") })
        try await orchestrator.recover()
        #expect(try options(try #require(try cards(desk).first)) == labels, "once")
        #expect(Card.closes("Close t3 and create a new task") == nil && Card.closes("Keep this goal open") == nil)
        #expect(Card.closes("Close this goal and restart it later: x") == Card.Closing(restarts: true))
        #expect(Card.closes("Close this goal: Nothing starts again") == Card.Closing(restarts: false))
    }
}

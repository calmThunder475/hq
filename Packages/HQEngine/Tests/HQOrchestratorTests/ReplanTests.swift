import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Trial finding 19: work that misses an input or a permission goes back to the CEO, never to a bigger model.
@Suite("The CEO re-plans what can't be done as planned")
struct ReplanTests {
    static func beyond(_ reason: String, cause: String? = nil, suggestion: String? = nil) -> String {
        var block = ["reason": reason]
        block["cause"] = cause
        block["suggestion"] = suggestion
        let data = (try? JSONEncoder().encode(block)) ?? Data()
        return "I can't.\n\n```hq-beyond\n\(String(bytes: data, encoding: .utf8) ?? "")\n```"
    }

    /// The CEO's answer to the trial: the Market researcher first, then the writer from those notes.
    static func change(_ tasks: [PlanTask]) -> String {
        let data = (try? JSONEncoder().encode(tasks)) ?? Data()
        return "```hq-replan\n{\"decision\": \"change\", \"tasks\": \(String(bytes: data, encoding: .utf8) ?? "")}\n```"
    }

    static var researchFirst: [PlanTask] {
        let research = NotesGoal.task(
            "t3-facts", "market-researcher", .think, ["t1"], "Save the facts in docs/facts.md.", makes: "docs/facts.md")
        let draft = NotesGoal.task(
            "t3", "content-writer", .build, ["t2", "t3-facts"], "Write docs/draft.md from docs/facts.md.",
            makes: "docs/draft.md")
        return [research, draft]
    }

    static func employee(_ desk: Desk, _ request: RunRequest) -> String {
        if request.task == "t3-facts" { desk.save("docs/facts.md") }
        return NotesGoal.done(desk, request)
    }

    func questions(_ desk: Desk) throws -> [QuestionRecord] {
        try desk.world.store.read { try QuestionRecord.order(Column("rowid")).fetchAll($0) }
    }

    /// The five reasons the trial's writer gave, and some a bigger model may help with.
    @Test func whatStopsATaskIsReadFromItsWords() {
        let inputs = [
            "t1's research never reached t3 and this session has no web access, so there are no sourced facts",
            "retried with nothing changed and the research is still missing; t3 needs t1's findings in its task text",
        ]
        let permissions = [
            "two blockers a bigger model won't fix: no research or web access in this session, and writes to the "
                + "worktree's docs/ folder are denied by permission settings",
            "this session has no research, no web access and was refused when saving to docs/",
            "retried unchanged with the same result: no research or web access, and saving to docs/ is refused",
        ]
        for reason in inputs { #expect(Blocker.classify(reason) == .inputs, "\(reason)") }
        for reason in permissions { #expect(Blocker.classify(reason).needsNewPlan, "\(reason)") }
        for reason in ["the parser defeats me", "no idea", "I can't find the race in the scheduler"] {
            #expect(Blocker.classify(reason) == .hard, "\(reason)")
        }
        #expect(BeyondBlock(reason: "it won't fit", cause: "inputs").blocker == .inputs)
    }

    @Test func missingInputsChangeThePlanAndTheGoalGoesOnByItself() async throws {
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting { return Self.change(Self.researchFirst) }
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 {
                return Self.beyond("the research isn't here", cause: "inputs", suggestion: "do the research first")
            }
            return Self.employee(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(try questions(desk).isEmpty, "the owner isn't asked")
        let events = try desk.world.store.events(goal: "g1").map(\.kind)
        #expect(!events.contains("router.step_up") && events.contains("task.replanned"))
        #expect(desk.sent("t3").allSatisfy { $0.route?.tier == .medium })
        #expect(desk.sent("t3").last?.resume == nil, "a fresh start under the new plan")
        #expect(desk.sent("t3").last?.prompt.contains("docs/facts.md`") == true, "with the new task's document")
        #expect(desk.sent("t1").count == 1, "finished work isn't done again")
        let ceo = try #require(desk.sent("t3", .meeting).first?.prompt)
        #expect(ceo.contains("the research isn't here") && ceo.contains("It suggests: do the research first"))
        #expect(try desk.world.store.tasks(goal: "g1").count == 8)
    }

    /// The trial's own words, as they wait in the database: the CEO re-plans before the writer runs again.
    @Test func theOwnersOwnWordsReachTheCEOFirst() async throws {
        let words = "Close t3. CEO: re-plan it so the Market researcher does the research first."
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting {
                return request.prompt.contains(words) ? Self.change(Self.researchFirst) : "Not sure."
            }
            if request.task == "t3", desk.sent("t3").count == 1 { return Self.beyond("no web access") }
            return Self.employee(desk, request)
        }
        let (orchestrator, stopped) = try await NotesGoal.start(desk, router: true)
        #expect(stopped == .waiting(["t3": .blocked(.question)]), "the CEO had no plan, so the owner hears")
        let card = try #require(try questions(desk).first)
        try await orchestrator.answerQuestion(card.id, answer: words)
        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("not finished"); return }
        #expect(desk.sent("t3").count == 2, "not once more under the old plan")
    }

    @Test func aChangeThatWouldFailTooIsSentBackOnce() async throws {
        var bad = Self.researchFirst
        bad[0].role = "content-writer"
        bad[0].instructions = "Search the web for facts and save docs/facts.md."
        let first = bad
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting {
                return Self.change(desk.sent("t3", .meeting).count == 1 ? first : Self.researchFirst)
            }
            if request.task == "t3", desk.sent("t3").count == 1 { return Self.beyond("no research", cause: "inputs") }
            return Self.employee(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(desk.sent("t3", .meeting).last?.prompt.contains("this role has no web access") == true)
    }

    @Test func anAnswerThatRefusesANewPlanIsJustAnAnswer() {
        var record = TaskRecord(goalId: "g1", task: NotesGoal.plan.tasks[2], at: Date(timeIntervalSince1970: 0))
        record.resumeNote = "The owner answered: Don't re-plan it, use the notes."
        #expect(TaskPipeline.replanRequest(record) == nil)
        record.resumeNote = "The owner answered: \(Card.replan.label): \(Card.replan.detail ?? "")"
        #expect(TaskPipeline.replanRequest(record) != nil)
        record.resumeNote = "HQ restarted; continue where you left off."
        #expect(TaskPipeline.replanRequest(record) == nil)
    }
}

import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Trial finding 20: a card offers what the team suggests and a new plan, never only the try that won't work.
@Suite("Question cards offer a way forward")
struct UsefulCardTests {
    struct Shown {
        var desk: Desk
        var orchestrator: Orchestrator
        var record: QuestionRecord
        var options: [HQQuestion.Option]
        var labels: [String] { options.map(\.label) }
    }

    func card(_ reply: @escaping @Sendable (Desk, RunRequest) -> String, router: Bool = true) async throws
        -> Shown
    {
        let desk = Desk(try World(), reply: reply)
        let (orchestrator, _) = try await NotesGoal.start(desk, router: router)
        let record = try #require(try desk.world.store.read { try QuestionRecord.fetchOne($0) })
        let options = try JSONDecoder().decode([HQQuestion.Option].self, from: Data(record.optionsJson.utf8))
        return Shown(desk: desk, orchestrator: orchestrator, record: record, options: options)
    }

    /// The card of trial finding 20, as it is now.
    @Test func theTrialsCardOffersTheWritersSuggestionAndANewPlan() async throws {
        let suggestion = "close t3 and start one research-and-write task instead"
        let shown = try await card { desk, request in
            if request.purpose == .meeting { return "I don't know." }
            guard request.task == "t3" else { return NotesGoal.done(desk, request) }
            return ReplanTests.beyond("no research or web access", cause: "permissions", suggestion: suggestion)
        }
        #expect(shown.labels == ["Do what the content writer suggests", "Ask the CEO to re-plan this task"])
        #expect(shown.options.first?.detail == suggestion)
        #expect(shown.record.recommended == Card.replan.label)
        #expect(!shown.record.question.contains("bigger model to try"))
        #expect(shown.record.question.contains("a bigger model wouldn't help"))
    }

    @Test func pickingTheSuggestionGivesItToTheCEO() async throws {
        let shown = try await card { desk, request in
            if request.purpose == .meeting {
                return request.prompt.contains("The owner says") ? ReplanTests.change(ReplanTests.researchFirst) : "?"
            }
            if request.task == "t3", desk.sent("t3").count == 1 {
                return ReplanTests.beyond("no facts to write from", cause: "inputs", suggestion: "research it first")
            }
            return ReplanTests.employee(desk, request)
        }
        let picked = shown.options[0]
        try await shown.orchestrator.answerQuestion(shown.record.id, answer: "\(picked.label): \(picked.detail ?? "")")
        guard case .readyToMerge = try await shown.orchestrator.advance("g1") else {
            Issue.record("not finished"); return
        }
        #expect(shown.desk.sent("t3", .meeting).last?.prompt.contains("research it first") == true)
    }

    @Test func anEmployeesQuestionAndAStuckTaskOfferANewPlanToo() async throws {
        let block = #"{"question": "How do I get the facts?", "options": [{"label": "Paste them"}], "kind": "product"}"#
        let question = try await card { desk, request in
            request.task == "t3" ? "```hq-question\n\(block)\n```" : NotesGoal.done(desk, request)
        }
        #expect(question.labels == ["Paste them", "Ask the CEO to re-plan this task"])
        let stuck = try await card { desk, request in
            if request.purpose == .meeting { return "I don't know." }
            return request.task == "t3" ? "Nothing to show." : NotesGoal.done(desk, request)
        }
        #expect(stuck.labels == ["Try again", "Ask the CEO to re-plan this task"])
    }

    @Test func hardWorkOnTheBiggestModelSaysWhatItRanOn() async throws {
        let shown = try await card { desk, request in
            request.task == "t3" ? ReplanTests.beyond("the argument won't hold") : NotesGoal.done(desk, request)
        }
        #expect(shown.record.question.contains("It already ran on Opus, the biggest size HQ uses."))
        #expect(shown.labels == ["Ask the CEO to re-plan this task", "Try once more"])
    }

    @Test func aMeetingsDecisionKeepsItsOwnOptions() {
        let card = Card(text: "Which?", options: [.init(label: "A")], kind: "decision")
        #expect(card.withReplan().options.map(\.label) == ["A"])
    }
}

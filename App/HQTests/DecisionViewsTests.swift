import Foundation
import HQModel
import HQStore
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

/// Owner change 13 in the app: the CEO's list, an escalated card and Settings → Approvals.
@Suite("Decided by the CEO")
@MainActor
struct DecisionViewsTests {
    static func decision(_ id: Int64, _ topic: DecisionTopic, _ question: String, _ choice: String, undo: Bool)
        -> CEODecision
    {
        var row = DecisionRecord(
            topic: topic, goal: topic == .temporaryStaff ? nil : "g1", question: question, choice: choice,
            why: "The goal asks for a page someone can read in five minutes.", rule: "The goal",
            at: Date().addingTimeInterval(-Double(id) * 1_500))
        row.id = id
        if undo { row.undoJson = "{}" }
        return CEODecision(row, goals: ["g1": "Bicycle light comparison"])
    }

    static let decisions = [
        decision(1, .question, "One page or two for the comparison?", "One page", undo: false),
        decision(
            2, .replan, "How does “Write the draft” go on? The research never reached the writer.",
            "Change the plan: Save the facts (market researcher), then Write the draft (content writer)", undo: true),
        decision(3, .temporaryStaff, "Hire another Backend developer 2?", "Hired Backend developer 2", undo: true),
    ]

    @Test func timesAreRelativeUnderADay() {
        let now = Date(timeIntervalSince1970: 1_782_400_000)
        #expect(When.words(now.addingTimeInterval(-20), now: now) == "Just now")
        #expect(When.words(now.addingTimeInterval(-250), now: now) == "4 min ago")
        #expect(When.words(now.addingTimeInterval(-7_300), now: now) == "2 h ago")
        #expect(!When.words(now.addingTimeInterval(-90_000), now: now).contains("ago"))
    }

    @Test func buttonsReadAsWords() {
        #expect(QuestionRow.verb("A") == "Choose A" && QuestionRow.verb("Vite") == "Choose Vite")
        #expect(QuestionRow.verb("Do what the CEO suggests") == "Do what the CEO suggests")
        #expect(QuestionRow.verb("Re-plan it as the CEO suggests") == "Re-plan it as the CEO suggests")
        #expect(QuestionRow.verb("Put it live") == "Put it live" && QuestionRow.verb("Yes") == "Yes")
        #expect(QuestionRow.verb("Try again") == "Try again" && QuestionRow.verb("Node") == "Choose Node")
    }

    @Test func pictures() async throws {
        var escalated = PendingQuestion(
            id: "q", goal: "g1", task: "t3", text: "Should the page go live on the company's site today?",
            options: ["Do what the CEO suggests: Keep it as a draft and look at it together first", "Put it live"],
            recommended: "Do what the CEO suggests", kind: "product")
        escalated.goalTitle = "Bicycle light comparison"
        let card = escalated
        var rights = DecisionRights()
        rights.hand(.web, toCEO: true)
        rights.ask(.init(topic: .question, about: "Which colour for the header?"))
        let settings = rights
        for dark in [false, true] {
            _ = try await Picture.draw(
                DecidedList(decisions: Self.decisions), "decided", CGSize(width: 760, height: 420), dark: dark)
            _ = try await Picture.draw(
                InboxCards(
                    approvals: [], questions: [card], plans: [], answer: { _, _ in }, answerQuestion: { _, _ in },
                    approvePlan: { _ in }), "escalated", CGSize(width: 760, height: 220), dark: dark)
            _ = try await Picture.draw(
                ApprovalForm(rights: .constant(settings)), "settings-approvals", CGSize(width: 560, height: 620),
                dark: dark)
        }
    }
}

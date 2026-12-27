import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

@Suite("Goal budget views", .serialized)
@MainActor
struct BudgetViewTests {
    static var goal: GoalSummary {
        var goal = GoalSummary(
            id: "g1", title: "Coffee shop website", state: .budgetPaused, report: nil, done: 2, planned: 5,
            problem: nil)
        goal.budget = GoalBudget(toolCalls: 300, tokens: 2_000_000)
        goal.used = GoalUse(toolCalls: 120, tokens: 2_045_300)
        return goal
    }

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let cards = InboxCards(
            approvals: [], questions: [], plans: [], answer: { _, _ in }, answerQuestion: { _, _ in },
            approvePlan: { _ in }, budgets: [Self.goal])
        _ = try await Picture.draw(cards, "budget-card", CGSize(width: 560, height: 260), dark: dark)
        let row = GoalRow(goal: Self.goal, model: AppModel(), isOpen: false) {}.background(Theme.surface)
        _ = try await Picture.draw(row, "budget-row", CGSize(width: 640, height: 80), dark: dark)
    }

    /// The card offers a budget that lets the work go on, and leaves the limit that wasn't reached.
    @Test func theCardOffersEnough() {
        let offered = Self.goal.budget.raised(past: Self.goal.used)
        #expect(offered == GoalBudget(toolCalls: 300, tokens: 4_000_000))
        #expect(!offered.isExceeded(by: Self.goal.used))
    }
}

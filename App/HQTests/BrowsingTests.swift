import HQModel
import HQOrchestrator
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

/// The UI specification's navigation: goals in the sidebar, back and forward, the window's title.
@Suite("Finding one's way")
@MainActor
struct BrowsingTests {
    private var model: AppModel {
        let model = AppModel()
        var done = GoalSummary(
            id: "c", title: "Poster", state: .readyToMerge, report: "# Poster", done: 2, planned: 2, problem: nil)
        done.started = Date(timeIntervalSince1970: 1_782_400_000)
        model.goals = TaskBoardViewTests.goals.map {
            var goal = $0
            if goal.id == "c" { goal.id = "merged" }
            return goal
        }
        model.goals.append(done)
        model.snapshot.items = [OwnerItem(id: "c", kind: .report, goal: "c", role: "ceo", title: "Poster")]
        return model
    }

    @Test func aGoalInTheSidebarNarrowsTheBoardThenReports() throws {
        let model = model
        #expect(model.activeGoals.map(\.id) == ["a", "b", "c"], "a merged goal is no longer under way")
        let poster = try #require(model.activeGoals.last), budget = try #require(model.activeGoals.first)
        model.choose(goal: poster)
        #expect(model.section == .taskBoard && model.goalOnPage?.id == "c")
        #expect(model.windowTitle == "Task board · Poster")
        model.section = .reports
        #expect(model.goalOnPage == nil && model.windowTitle == "Reports", "a page opens with every goal")
        #expect(ReportsView(model: model).reports.count == 2)
        model.choose(goal: poster)
        #expect(model.section == .reports && ReportsView(model: model).reports.map(\.id) == ["c"])
        model.choose(goal: budget)
        #expect(model.section == .taskBoard, "without a Report, its tasks")
        model.goals.removeAll { $0.id == "a" }
        #expect(model.goalOnPage == nil && model.windowTitle == "Task board")
    }

    @Test func backAndForwardRetraceTheWay() throws {
        let model = model
        model.goBack()
        #expect(model.section == .office, "nowhere to go back to")
        model.section = .inbox
        model.section = .inbox
        model.choose(goal: try #require(model.activeGoals.first))
        model.goBack()
        #expect(model.section == .inbox)
        model.goBack()
        #expect(model.section == .office && model.trail.past.isEmpty)
        model.goForward()
        model.goForward()
        #expect(model.goalOnPage?.id == "a" && model.trail.next.isEmpty)
        model.goBack()
        model.section = .usage
        #expect(model.trail.next.isEmpty, "a new page ends the way forward")
        for index in 0..<120 { model.section = index.isMultiple(of: 2) ? .inbox : .usage }
        #expect(model.trail.past.count == Trail.longest)
    }

    @Test func aGoalsMarkFollowsTheStatusMap() {
        func symbol(_ change: (inout GoalSummary) -> Void, waits: Bool = false) -> String {
            var goal = TaskBoardViewTests.goals[1]
            change(&goal)
            return GoalLabel(goal: goal, waits: waits).mark.symbol
        }
        #expect(symbol { _ in } == "circle.fill")
        #expect(symbol({ _ in }, waits: true) == "exclamationmark.circle.fill")
        #expect(symbol { $0.state = .readyToMerge } == "exclamationmark.circle.fill")
        #expect(symbol { $0.stalled = true } == "exclamationmark.triangle.fill")
        #expect(symbol { $0.waitsFor = "Logo" } == "clock")
    }

    /// The state table's sentences: a quiet office, an answer that arrived.
    @Test func aQuietOfficeSaysWhatToDo() {
        let model = AppModel()
        #expect(OfficeBar(model: model).line == "The office is quiet. Press ⌘N to give the CEO a goal.")
        model.snapshot.working = 2
        #expect(OfficeBar(model: model).line == "2 working")
        #expect(ApprovalAnswer.allowOnce.done == "Allowed for this run.")
        #expect(ApprovalAnswer.allowNetwork(domains: ["swift.org"]).done == "swift.org allowed for this run.")
    }

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let model = model
        model.choose(goal: try #require(model.activeGoals.dropFirst().first))
        let page = HStack(spacing: 0) {
            Sidebar(model: model).frame(width: 220)
            Divider()
            GoalList(model: model)
        }
        _ = try await Picture.draw(
            page.background(Theme.surface), "browsing", CGSize(width: 900, height: 460), dark: dark)
    }
}

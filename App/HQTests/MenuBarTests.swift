import Foundation
import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

@Suite("The menu bar and Reports' buttons", .serialized)
@MainActor
struct MenuBarTests {
    private var model: AppModel {
        let model = AppModel()
        let call = PendingApproval(
            id: "a1", goal: "g1", task: "t1", role: "frontend-developer", tool: "Bash",
            summary: "npm install\nnpm test",
            pattern: nil, domains: [], createdAt: Date(timeIntervalSince1970: 1_782_400_000))
        model.snapshot = OfficeSnapshot(
            working: 3, approvals: [call], goals: 1,
            items: [
                OwnerItem(id: "a1", kind: .heldCall, goal: "g1", role: "frontend-developer", title: "npm install"),
                OwnerItem(id: "g2", kind: .report, goal: "g2", role: "ceo", title: "Coffee shop website"),
            ])
        return model
    }

    @Test func whatWaitsLeadsToItsPage() throws {
        let model = model
        #expect(model.statusLine == "3 working · 2 waiting" && model.waitingCount == 2)
        let report = try #require(model.snapshot.items.last)
        #expect(MenuBarContent.line(report) == "Report: Coffee shop website")
        model.open(report)
        #expect(model.section == .reports && model.reportShown == "g2")
        #expect(MenuBarContent.short("npm install\nnpm test", 80) == "npm install…")
        #expect(MenuBarContent.short("npm install", 5) == "npm i…" && MenuBarContent.short("ls", 5) == "ls")
    }

    @Test func theIconSaysTroubleFirstThenThePause() {
        #expect(MenuBarLabel.symbol(troubled: false, paused: false) == nil)
        #expect(MenuBarLabel.symbol(troubled: false, paused: true) == "pause.circle")
        #expect(MenuBarLabel.symbol(troubled: true, paused: true) == "exclamationmark.triangle")
        let model = model
        (model.snapshot.isPaused, model.snapshot.working) = (true, 0)
        #expect(model.statusLine == "Everyone is paused · 2 waiting")
    }

    @Test func onlyTheEditorsOnThisMacAreOffered() {
        #expect(CodeEditor.installed { _ in nil }.isEmpty)
        #expect(CodeEditor.installed { $0 == "com.microsoft.VSCode" ? URL(filePath: "/x") : nil } == [.code])
        #expect(CodeEditor.installed(CodeEditor.onThisMac).contains(.xcode))
    }

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let goal = GoalSummary(
            id: "g2", title: "Coffee shop website", state: .readyToMerge,
            report: "# Coffee shop website\n\nA one-page site with the menu, opening hours and a map.\n", done: 5,
            planned: 5, problem: nil)
        let model = model
        model.goals = [goal]
        _ = try await Picture.draw(
            ReportDetail(model: model, goal: goal, folder: URL(filePath: "/tmp")).background(Theme.surface),
            "report-buttons", CGSize(width: 860, height: 300), dark: dark)
        _ = try await Picture.draw(
            ReportWindow(model: model, goal: "g2").background(Theme.surface), "report-window",
            CGSize(width: 560, height: 300), dark: dark)
        _ = try await Picture.draw(
            VStack(alignment: .leading) { MenuBarContent(model: model) }.padding().background(Theme.surface),
            "menu-bar", CGSize(width: 360, height: 360), dark: dark)
    }
}

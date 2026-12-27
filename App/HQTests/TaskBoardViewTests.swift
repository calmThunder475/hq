import AppKit
import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

/// Trial finding 27: the board's groups, rows and buttons.
@Suite("Task board")
@MainActor
struct TaskBoardViewTests {
    static func goal(_ id: String, _ title: String, _ state: GoalState, done: Int = 0) -> GoalSummary {
        var goal = GoalSummary(
            id: id, title: title, state: state, report: state == .merged ? "# Report" : nil, done: done,
            planned: state == .planning ? 0 : 3, problem: nil)
        goal.started = Date(timeIntervalSince1970: 1_782_400_000)
        if state != .planning {
            goal.tasks = (1...3).map {
                TaskSummary(
                    id: "t\($0)", title: "Step \($0)", role: "backend-developer", state: $0 <= done ? .done : .planned,
                    dependsOn: [], detail: nil)
            }
        }
        return goal
    }

    static let goals = [
        goal("a", "Recipe planner (product, data, engineering)", .planning),
        goal(
            "b", "Recipe box with a title that is long enough to take two lines in a narrow window", .running, done: 1),
        goal("c", "Bicycle light comparison (research, writing, fact-check)", .merged, done: 3),
    ]

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let model = AppModel()
        _ = try await Picture.draw(
            TaskBoard(goals: Self.goals, model: model), "board", CGSize(width: 900, height: 480), dark: dark)
        _ = try await Picture.draw(
            TaskBoard(goals: Self.goals, model: model), "board-narrow", CGSize(width: 560, height: 480), dark: dark)
        _ = try await Picture.draw(
            TaskBoard(goals: [Self.goals[0]], model: model), "board-one", CGSize(width: 900, height: 240), dark: dark)
        var waiting = Self.goal("d", "Website check", .running)
        waiting.waitsFor = "Coffee shop website"
        _ = try await Picture.draw(
            TaskBoard(goals: [waiting], model: model), "board-waits", CGSize(width: 900, height: 280), dark: dark)
        let name = "\u{201C}Coffee shop website\u{201D}"
        let card = PendingQuestion(
            id: "q", goal: "d", task: "t1",
            text: "This goal needs the work of \(name), which isn't in it.\n\nThe frontend developer can't do it as "
                + "planned: the website isn't in this worktree, so there is nothing to review.",
            options: [
                "Close this goal and restart it when \(name) is merged: HQ keeps the plan and starts it by itself "
                    + "then, from that goal's files",
                "Close this goal: Nothing starts again. Its history is kept and its files go to the Trash",
                "Ask the CEO to re-plan this task: The CEO changes who does it, what it gets or its steps",
            ], recommended: "Close this goal and restart it when \(name) is merged", kind: "stuck")
        _ = try await Picture.draw(
            QuestionRow(question: card) { _ in }.padding(16).background(Theme.surface), "close-card",
            CGSize(width: 900, height: 280), dark: dark)
        let sheet = BringSheet(
            goal: Self.goals[2], model: model,
            work: .init(folder: URL(filePath: "/tmp/x"), files: ["comparison.md", "sources/links.md"]),
            folder: URL(filePath: "/Users/me/Projects/Notes"))
        _ = try await Picture.draw(sheet, "bring", CGSize(width: 560, height: 440), dark: dark)
    }

    /// 27c: grey text on the board, the banner strip and the raised panels reads at 4.5 to 1 or better.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func greyTextMeetsAA(look: NSAppearance.Name) throws {
        func light(_ name: String) throws -> Double {
            var found: NSColor?
            NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
                found = NSColor(named: name)?.usingColorSpace(.sRGB)
            }
            let color = try #require(found)
            func part(_ value: CGFloat) -> Double {
                value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(color.redComponent) + 0.7152 * part(color.greenComponent)
                + 0.0722 * part(color.blueComponent)
        }
        for back in ["Surface", "SurfaceRaised"] {
            let pair = [try light("TextMuted"), try light(back)].sorted()
            #expect((pair[1] + 0.05) / (pair[0] + 0.05) >= 4.5, "\(back)")
        }
    }
}

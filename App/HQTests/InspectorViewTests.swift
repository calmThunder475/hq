import AppKit
import HQBuilding
import HQGit
import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

/// The inspector and the Activity page with made-up work.
@Suite("Inspector and Activity")
@MainActor
struct InspectorViewTests {
    static let now = Date(timeIntervalSince1970: 1_782_400_000)
    static let size = CGSize(width: 300, height: 700)

    static func work(_ state: TaskState, isRunning: Bool) -> EmployeeNow {
        func line(_ id: Int, _ kind: LogLine.Kind, _ text: String) -> LogLine {
            LogLine(id: id, time: now.addingTimeInterval(Double(id)), kind: kind, text: text)
        }
        return EmployeeNow(
            goal: "g", goalTitle: "Coffee shop website",
            task: TaskSummary(
                id: "t1", title: "Build the menu page with its opening hours", role: "backend-developer", state: state),
            purpose: "Working", isRunning: isRunning, started: now,
            log: [
                line(1, .said, "I'll read the page first, then add the opening hours under the menu."),
                line(2, .did, "Read src/menu.html"), line(3, .did, "Changed src/menu.html"),
                line(4, .trouble, "npm test: 1 test failed: the hours aren't sorted by day"),
                line(5, .said, "The days have to be sorted. I'll fix that and run the tests again."),
                line(6, .did, "Ran npm test"),
            ])
    }

    private func model(_ now: EmployeeNow?) throws -> (AppModel, Worker) {
        let model = AppModel()
        model.building = .opening()
        let worker = try #require(model.building?.workers["backend_developer"])
        model.inspector.choose(worker.id)
        model.inspector.now = now
        return (model, worker)
    }

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let (model, worker) = try model(Self.work(.working, isRunning: true))
        let panel = EmployeeInspector(model: model, worker: worker)
        model.inspector.files =
            [FileStat(path: "src/menu.html", added: 42, removed: 7)]
            + (1...6).map { FileStat(path: "src/pages/opening-hours/day-\($0).html", removed: 0) }
        _ = try await Picture.draw(panel, "inspector-now", Self.size, dark: dark)
        var failed = Self.work(.paused, isRunning: false)
        failed.crash = CrashDetails(
            sessionID: "5f0c", logPath: "~/Library/Application Support/HQ/logs/5f0c.jsonl", lastLines: ["one", "two"],
            stderrTail: ["Error: the connection closed"])
        model.inspector.now = failed
        model.inspector.files = []
        model.inspector.problem = "They wait for your answer. Give it on the card in your Inbox."
        _ = try await Picture.draw(panel, "inspector-crash", Self.size, dark: dark)
        model.inspector.page = .history
        model.inspector.history = Self.history
        _ = try await Picture.draw(panel, "inspector-history", Self.size, dark: dark)
        _ = try await Picture.draw(
            EmployeeInspector(model: model, worker: nil), "inspector-empty", CGSize(width: 300, height: 300), dark: dark
        )
        model.activity.entries = Self.activity
        _ = try await Picture.draw(
            ActivityView(model: model).background(Theme.surface), "activity", CGSize(width: 900, height: 480),
            dark: dark)
    }

    static let history: [HistoryEntry] = [
        entry("Build the menu page with its opening hours", .work, passed: true, 0),
        entry("Reviewed \u{201C}Choose the colours\u{201D}", .review, passed: false, 1),
        entry("Meeting about \u{201C}Choose the colours\u{201D}", .meeting, passed: nil, 2),
        entry("Training", .training, passed: nil, 3),
    ]

    static func entry(_ title: String, _ kind: HistoryEntry.Kind, passed: Bool?, _ days: Double) -> HistoryEntry {
        var entry = HistoryEntry(
            id: title, kind: kind, date: now.addingTimeInterval(-86_400 * days), seconds: 754, goal: "g",
            goalTitle: kind == .training ? "" : "Coffee shop website", project: "", task: "t", title: title,
            tokens: 182_000)
        entry.passed = passed
        entry.hasReport = kind == .work
        if kind == .meeting { entry.documents = [URL(filePath: "/notes.md")] }
        return entry
    }

    static let activity = [
        happened(0, .goals, "The Report for \u{201C}Coffee shop website\u{201D} is ready", nil),
        happened(1, .tasks, "\u{201C}Build the menu page\u{201D} passed its test", "backend-developer"),
        happened(2, .trouble, "\u{201C}Choose the colours\u{201D} stopped and waits", "ui-ux-designer"),
        happened(3, .decisions, "A meeting decided about \u{201C}Choose the colours\u{201D}", "ui-ux-designer"),
        happened(4, .people, "Noor joined for a while", nil),
    ]

    static func happened(_ index: Int, _ kind: ActivityEntry.Kind, _ text: String, _ who: String?) -> ActivityEntry {
        ActivityEntry(
            id: Int64(100 - index), date: now.addingTimeInterval(Double(-index) * 20_000), kind: kind, text: text,
            goal: "g", goalTitle: "Coffee shop website", employee: who)
    }

    @Test func whatTheOwnerMayDo() {
        let live = Self.work(.working, isRunning: true)
        #expect(live.canPause && live.canStop && live.canWrite && !live.canResume)
        let paused = Self.work(.paused, isRunning: false)
        #expect(!paused.canPause && paused.canResume && paused.canStop && paused.canWrite)
        let planned = Self.work(.planned, isRunning: false)
        #expect(planned.canPause && !planned.canWrite)
        for state in [TaskState.done, .failed, .asleep, .blocked(.question)] {
            let now = Self.work(state, isRunning: false)
            #expect(!now.canPause && !now.canStop && !now.canWrite)
        }
        var over = live
        over.isOver = true
        #expect(!over.canPause && !over.canStop && !over.canWrite)
    }

    @Test func someoneElseStartsClean() throws {
        let (model, _) = try model(Self.work(.working, isRunning: true))
        model.inspector.history = Self.history
        model.inspector.drafts["backend-developer"] = "Look at"
        model.inspector.choose("backend_developer")
        #expect(model.inspector.now != nil, "the same person stays")
        model.inspector.choose("tech_lead")
        #expect(model.inspector.employee == "tech-lead" && model.inspector.now == nil)
        #expect(model.inspector.history.isEmpty && model.inspector.drafts["backend-developer"] == "Look at")
        #expect(model.deskKeys.count == 9 && Set(model.deskKeys.map(\.id)).count == 9)
    }

    /// The office's ids turn back into the staff's.
    @Test func everyoneHasAStaffID() {
        for look in Roster.all { #expect(Roster.key(InspectorModel.staffID(look.role)) == look.role) }
    }
}

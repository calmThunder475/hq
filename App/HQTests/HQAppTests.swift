import Foundation
import HQModel
import HQOrchestrator
import HQRuntime
import Testing

@testable import HQ
@testable import HQCanary

@Suite("App shell")
struct HQAppTests {
    @Test("the sidebar lists its sections in order")
    func sidebarOrder() {
        #expect(
            SidebarItem.allCases.map(\.rawValue)
                == [
                    "Office", "Task board", "Projects", "Inbox", "Reports", "Usage", "Office items", "Activity",
                    "Meetings",
                ])
    }

    @Test("the menu bar status line reads as DESIGN.md writes it")
    func statusLine() {
        #expect(OfficeStatus.quiet == "Office is quiet")
    }

    @Test("a notification answer that arrives before the office is open is kept, not lost")
    @MainActor
    func answerBeforeLaunchIsQueued() {
        let model = AppModel()
        model.answer("a1", .allowOnce)
        model.notifier.onAnswer?("a2", .deny)
        #expect(model.queued.map(\.0) == ["a1", "a2"])
    }

    @Test("a message about something done goes by itself; a failure stays until it's closed (trial finding 24)")
    @MainActor
    func doneNoticesFade() async throws {
        let model = AppModel()
        model.announce("Discarded.", for: .milliseconds(50))
        #expect(model.notice == "Discarded.")
        for _ in 0..<100 where model.notice != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.notice == nil)
        model.announce("Discarded.", for: .milliseconds(50))
        model.notice = "Merge didn't happen: a conflict"
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.notice == "Merge didn't happen: a conflict", "an older message's timer doesn't take it away")
    }

    @Test("a goal's usage reads in one line, with the cached share")
    func usageLine() {
        let usage = GoalUsage(
            id: "g1", title: "G", runs: 3, toolCalls: 17, inputTokens: 10_000, outputTokens: 2_210,
            cacheReadTokens: 440_000, cacheWriteTokens: 100)
        #expect(UsageView.line(usage) == "3 runs · 17 tool calls · 452,310 tokens (440,100 from cache)")
    }

    @Test("⌘1 to ⌘8 stay as they were, and Projects is ⌘9")
    func sectionShortcuts() {
        #expect(SidebarItem.allCases.map(\.shortcut.character) == ["1", "2", "9", "3", "4", "5", "6", "7", "8"])
    }

    @Test("the self-test's result says pass or fail in words (trial finding 12)")
    func selfTestResult() {
        let checks = CanaryCheck.Name.allCases.map { CanaryCheck($0, true, "") }
        let passed = SelfTestResult(CanaryReport(version: "9.9.9", ranAt: .distantPast, checks: checks))
        #expect(passed.passed)
        #expect(passed.text == "The self-test passed. Claude Code 9.9.9 can take on work.")
        #expect(!SelfTestResult(CanaryReport(version: "9.9.9", ranAt: .distantPast, checks: [])).passed)
        #expect(!SelfTestResult(nil).passed)
    }
}

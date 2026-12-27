import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQRuntime

/// The employee inspector and the Activity feed, on a goal played by scripted employees.
@Suite("Inspector, History and Activity", .serialized)
struct InspectorTests {
    private func played() async throws -> (OfficeRig, URL) {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        let runs = try TwoTaskGoal.workScripts()
        let rig = try OfficeRig(claude: try OfficeRig.standIn(in: bin, version: "2.1.353"), staff: EvalTests.repo) {
            try TwoTaskGoal.scripted(runs, paths: $0)
        }
        try await rig.office.launch()
        try await TwoTaskGoal.create(in: rig.office, budgetToolCalls: nil)
        _ = await rig.office.kick(TwoTaskGoal.id)
        return (rig, bin)
    }

    @Test func aFinishedGoalIsInEveryonesHistory() async throws {
        let (rig, bin) = try await played()
        defer { try? FileManager.default.removeItem(at: bin) }
        let office = rig.office
        let now = try #require(try await office.now(of: "backend-developer"))
        #expect(now.goal == TwoTaskGoal.id && now.task.id == "b1" && now.task.state == .done && !now.isRunning)
        #expect(!now.canPause && !now.canStop && now.crash == nil)
        #expect(now.log.last?.text == "Finished." && now.log.contains { $0.kind == .said || $0.kind == .ended })
        #expect(await office.changes(goal: TwoTaskGoal.id, task: "nothing").isEmpty)

        let work = try await office.history(of: "backend-developer")
        #expect(work.map(\.kind) == [.work] && work.first?.title == "Make up the code word")
        #expect(work.first?.passed == true && work.first?.hasReport == true)
        let lead = try await office.history(of: "tech-lead")
        #expect(Set(lead.map(\.kind)).isSuperset(of: [.work, .review]))
        #expect(try await office.history(of: "ceo").contains { $0.kind == .planning })
        #expect(try await office.history(of: "sales-representative").isEmpty)
        #expect(try await office.now(of: "sales-representative") == nil)
        #expect(try await office.history(of: "backend-developer", matching: "CODE word").count == 1)
        #expect(try await office.history(of: "backend-developer", matching: "100%").isEmpty)
        #expect(try await office.history(of: "tech-lead", kind: .review).allSatisfy { $0.kind == .review })
        let oldest = try #require(lead.last)
        #expect(try await office.history(of: "tech-lead", before: oldest.date).isEmpty, "the page before the first")

        let feed = try await office.activity()
        #expect(feed.first?.text.contains("is ready") == true && feed.map(\.id) == feed.map(\.id).sorted(by: >))
        #expect(feed.contains { $0.text == "Finished \u{201C}Make up the code word\u{201D}" })
        #expect(feed.contains { $0.employee == "backend-developer" })
        let page = try await office.activity(limit: 3)
        let next = try await office.activity(before: page.last?.id, limit: 3)
        #expect(page + next == Array(feed.prefix(6)))
        #expect(try await office.activity(.people).isEmpty)
        #expect(try await office.activity(.goals).allSatisfy { $0.kind == .goals })
        await rig.tearDown()
    }

    @Test func theLogIsInPlainWords() {
        func text(_ event: AgentEvent) -> String? { Office.words(for: event)?.1 }
        #expect(text(.toolStart(id: "1", name: "Bash", summary: "npm test")) == "Ran npm test")
        #expect(text(.toolStart(id: "1", name: "Edit", summary: "a.swift")) == "Changed a.swift")
        #expect(text(.toolResult(id: "1", isError: false, summary: "ok")) == nil)
        #expect(text(.toolResult(id: "1", isError: true, summary: "")) == "That didn't work.")
        #expect(text(.other("system/thinking_tokens")) == nil && text(.exited(status: 0)) == nil)
    }

    /// Every kind in the feed has a sentence of its own.
    @Test func everyActivityHasWords() async throws {
        let rig = try OfficeRig()
        let store = rig.office.store
        for kind in ActivityWords.all.keys.sorted() {
            _ = try store.append(EventRecord(timestamp: store.now(), kind: kind, goalId: "g", taskId: "t"))
        }
        let feed = try await rig.office.activity(limit: 100)
        #expect(feed.count == ActivityWords.all.count)
        for entry in feed { #expect(!entry.text.contains("."), "\(entry.text) is a sentence, not a code") }
        await rig.tearDown()
    }
}

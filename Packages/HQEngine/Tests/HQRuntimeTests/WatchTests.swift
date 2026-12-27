import Foundation
import HQGit
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters
@testable import HQOrchestrator
@testable import HQRuntime

/// Watch: what it shows of a developer's, a writer's and an analyst's work, and that it only works while watched.
@Suite("Watch", .serialized)
struct WatchTests {
    /// A goal with one task whose worktree and log the test writes itself.
    struct Desk {
        let rig = Result { try OfficeRig() }
        let repo: GoalRepo
        let worktree: URL
        let log: URL
        var office: Office { get throws { try rig.get().office } }

        init(role: String, documents: [String] = []) throws {
            let office = try rig.get().office, now = office.store.now()
            repo = try office.git.prepare(goal: "g1", kind: .none)
            worktree = try office.git.addWorktree(repo, task: "t1")
            log = SessionLog.url(office.setup.paths, goal: "g1", session: "s1")
            var goal = GoalRecord(
                id: "g1", title: "Coffee shop", prompt: "p", workspaceKind: .none, state: .running, createdAt: now,
                updatedAt: now)
            goal.repoJson = String(bytes: try JSONEncoder().encode(repo), encoding: .utf8)
            let task = PlanTask(
                id: "t1", role: role, title: "The work", instructions: "", dependsOn: [],
                doneWhen: documents.map { .file($0) }, phase: .build, touches: [])
            let plan = Plan(size: .small, ui: false, tasks: [task])
            goal.planJson = String(bytes: try JSONEncoder().encode(plan), encoding: .utf8)
            var record = TaskRecord(goalId: "g1", task: task, at: now)
            record.employeeId = role
            record.worktree = worktree.path
            record.set(.working, at: now)
            var session = SessionRecord(
                id: "s1", goalId: "g1", taskId: "t1", purpose: "work", attempt: 1, resumed: false, startedAt: now)
            (session.employeeId, session.logPath) = (role, log.path)
            let rows = (goal, record, session)
            try office.store.write { db in
                try rows.0.insert(db)
                try rows.1.insert(db)
                try rows.2.insert(db)
            }
            try heard(.text("Starting."))
        }

        func heard(_ event: AgentEvent) throws {
            let office = try office
            let payload = String(bytes: try JSONEncoder().encode(event), encoding: .utf8) ?? ""
            try SessionLog.append(
                "agent.event", payload: payload, at: office.store.now(), to: log, redactor: office.store.redactor)
        }

        func write(_ text: String, _ name: String, in folder: URL? = nil) throws {
            let url = (folder ?? worktree).appending(path: name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }

        func look(_ role: String, file: String? = nil) async throws -> WatchView {
            let office = try office
            let target = try #require(await office.watchTarget(role))
            return WatchReader(git: office.git, redactor: office.store.redactor).read(target, file: file)
        }
    }

    @Test func aDevelopersChangesAndCommands() async throws {
        let desk = try Desk(role: "backend-developer")
        try desk.write("<h1>Menu</h1>\n", "menu.html")
        try desk.write("let key = \"sk-ant-api03-\(String(repeating: "a", count: 40))\"\nlet b = 2\n", "main.js")
        try desk.heard(.toolStart(id: "1", name: "Bash", summary: "npm test \(desk.worktree.path)/main.js"))
        try desk.heard(.toolResult(id: "1", isError: true, summary: "1 failed"))
        try desk.heard(.toolStart(id: "2", name: "WebFetch", summary: "https://example.com/docs"))
        let view = try await desk.look("backend-developer", file: "main.js")
        #expect(view.goalTitle == "Coffee shop" && Set(view.files) == ["menu.html", "main.js"])
        #expect(view.file?.changes.map(\.kind) == [.added, .added])
        guard case .text(let text) = view.file?.preview else { Issue.record("not text"); return }
        #expect(!text.contains("sk-ant-api03") && view.file?.changes.first?.text.contains("sk-ant-api03") == false)
        #expect(view.terminal.map(\.text) == ["Ran npm test main.js", "1 failed"], "paths without the folder")
        #expect(view.sources == ["https://example.com/docs"])
        let page = try await desk.look("backend-developer", file: "menu.html")
        guard case .web(_, let root) = page.file?.preview else { Issue.record("not a page"); return }
        #expect(root == desk.worktree)
        // A link out of the folder isn't followed.
        try FileManager.default.createSymbolicLink(
            at: desk.worktree.appending(path: "out.txt"), withDestinationURL: URL(filePath: "/etc/hosts"))
        #expect(try await !desk.look("backend-developer").files.contains("out.txt"))
        await try desk.rig.get().tearDown()
    }

    @Test func aWritersDocumentAndAnAnalystsTable() async throws {
        let desk = try Desk(role: "data-analyst", documents: ["docs/report.md"])
        let scratch = try desk.office.setup.paths.scratch.appending(path: "g1")
        try desk.write("# Prices\n", "docs/report.md", in: scratch)
        try desk.write("# Not theirs\n", "docs/other.md", in: scratch)
        try desk.write("shop,price\n\"Bean, there\",\"3 \"\"50\"\"\"\n", "prices.csv")
        let table = try await desk.look("data-analyst", file: "prices.csv")
        #expect(Set(table.files) == ["docs/report.md", "prices.csv"])
        #expect(table.file?.preview == .table([["shop", "price"], ["Bean, there", "3 \"50\""]]))
        let document = try await desk.look("data-analyst", file: "docs/report.md")
        #expect(document.file?.preview == .markdown("# Prices\n") && document.file?.changes.isEmpty == true)
        await try desk.rig.get().tearDown()
    }

    /// Within a second of the save, and with nobody watching nothing is open any more.
    @Test(.timeLimit(.minutes(1))) func updatesWithinASecondAndStopsWithTheReader() async throws {
        let desk = try Desk(role: "backend-developer"), office = try desk.office
        #expect(FolderWatch.open.withLock { $0 } == 0)
        var saved: ContinuousClock.Instant?
        for await view in office.watch("backend-developer") {
            if view?.file?.name == "live.txt" { break }
            guard saved == nil else { continue }
            #expect(FolderWatch.open.withLock { $0 } == 1)
            try await Task.sleep(for: .milliseconds(300))
            try desk.write("hello\n", "live.txt")
            saved = .now
        }
        #expect(ContinuousClock.now - (try #require(saved)) < .seconds(1))
        for _ in 0..<50 where FolderWatch.open.withLock({ $0 }) > 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(FolderWatch.open.withLock { $0 } == 0)
        await try desk.rig.get().tearDown()
    }
}

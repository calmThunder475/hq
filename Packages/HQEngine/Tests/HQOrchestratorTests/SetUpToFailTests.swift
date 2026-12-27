import Foundation
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Trial finding 18: a task its role couldn't do, documents nobody could save, and findings that never arrived.
@Suite("A task is never set up to fail")
struct SetUpToFailTests {
    static let context = PlanContext(
        hiredRoles: Set(RoleCardRunTests.staff.cards.keys),
        documentsOnlyRoles: Set(RoleCardRunTests.staff.cards.keys.filter(RoleCardRunTests.staff.documentsOnly)),
        rolePermissions: RoleCardRunTests.staff.cards.mapValues(\.permissions),
        departments: RoleCardRunTests.staff.cards.mapValues(\.department))

    func issues(_ change: (inout [PlanTask]) -> Void) -> [ValidationIssue] {
        var plan = NotesGoal.plan
        change(&plan.tasks)
        if case .failure(let found) = PlanValidator.validate(plan, context: Self.context) { return found.issues }
        return []
    }

    @Test func theCheckerRejectsATaskItsRoleCannotDo() {
        #expect(issues { _ in }.isEmpty, "the plan itself is fine")
        let web = issues { $0[2].instructions = "Search the web for prices, then write docs/draft.md." }
        #expect(web.map(\.path) == ["tasks[2].role"])
        #expect(web.first?.rule.contains("no web access") == true)
        #expect(web.first?.example.contains("market-researcher") == true)
        #expect(issues { $0[2].title = "Research and write the page" }.first?.rule.contains("no web access") == true)
        let repo = issues { $0[2].touches = ["page.md"] }
        #expect(repo.first?.rule.contains("writes only documents under docs/") == true)
        #expect(
            issues { $0[6].doneWhen = [.file("docs/retro.md")] }.map(\.path) == ["tasks[6].role"])
        #expect(issues { $0[4].role = "qa-engineer" }.contains { $0.rule.contains("can't write that file") })
    }

    @Test func aTaskThatReadsAColleaguesDocumentWaitsForIt() {
        let found = issues { $0[1].dependsOn = [] }
        #expect(Set(found.map(\.path)) == ["tasks[1].depends_on", "tasks[2].depends_on"])
        #expect(found.first?.example == "add \"t1\" to depends_on")
    }

    @Test func documentsReachTheNextTaskAndTheGoalFinishes() async throws {
        let desk = Desk(try World()) { NotesGoal.done($0, $1) }
        let (_, progress) = try await NotesGoal.start(desk)
        guard case .readyToMerge(let report) = progress else {
            Issue.record(
                "\(progress)"
            )
            return
        }
        #expect(report.documents == ["brief.md", "check.md", "draft.md", "research.md", "review.md"])
        #expect(report.files.map(\.path) == ["docs/final.md"])
        let docs = desk.world.paths.scratch.appending(path: "g1/docs").path
        let writer = try #require(desk.sent("t3").first?.prompt)
        #expect(desk.sent("t3").count == 1, "documents need no commit on the branch")
        #expect(writer.contains("Save your documents in \(docs)/"))
        #expect(writer.contains("t1, Task t1 (market-researcher): `\(docs)/research.md`; notes with sources"))
        // The CEO's choice of reviewer and fact-checker holds, with the tools their findings need.
        #expect(desk.sent("t4", .review).map(\.role) == ["marketing-manager"])
        #expect(desk.sent("t5", .qa).map(\.role) == ["market-researcher"])
        #expect(desk.sent("t5", .qa).first?.limits?.tools.contains("WebFetch") == true)
        #expect(desk.sent("t4", .review).first?.limits?.tools.contains("Write") == true)
        #expect(desk.sent("t4", .review).first?.limits?.worktreeWritable == false)
        #expect(desk.sent("t3", .review).map(\.role) == ["marketing-manager"], "a colleague from the same department")
    }

    @Test func aDraftWithUnknownContactsGoesBackToItsWriter() async throws {
        let desk = Desk(try World()) { desk, request in
            if request.task == "t3", request.purpose == .work {
                let first = desk.sent("t3").count == 1
                desk.save("docs/draft.md", first ? "Write to sam@rival.io." : "Write to [your address].")
                return "The draft is saved."
            }
            return NotesGoal.done(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk)
        guard case .readyToMerge = progress else { return #expect(Bool(false), "\(progress)") }
        #expect(desk.sent("t3").count == 2)
        #expect(desk.sent("t3").last.map { $0.prompt + ($0.resume?.note ?? "") }?.contains("sam@rival.io") == true)
        #expect(desk.sent("t3", .review).count == 1, "nobody reviews a draft that breaks a rule")
    }

    @Test func aTaskIsNotDoneUntilItsDocumentIsThere() async throws {
        let desk = Desk(try World()) { desk, request in
            if request.task == "t1", desk.sent("t1").count == 1 { return "Here it is." }
            return NotesGoal.done(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(desk.sent("t1").count == 2)
        #expect(desk.sent("t1").last?.prompt.contains("Not saved yet: docs/research.md doesn't exist") == true)
    }

    /// As the trial's goal stands: an older HQ called t1 done with neither its document nor its notes kept. Its
    /// closing words still arrive, from the run's log.
    @Test func anUnsavedDocumentsWordsAreHandedOver() async throws {
        let desk = Desk(try World()) { desk, request in
            let done = NotesGoal.done(desk, request)
            guard request.task == "t2" else { return request.task == "t1" ? "80 facts, https://example.com/a" : done }
            for lost in ["docs/research.md", "notes/t1.md"] {
                try? FileManager.default.removeItem(at: desk.world.paths.scratch.appending(path: "g1/\(lost)"))
            }
            return done
        }
        _ = try await NotesGoal.start(desk)
        let notes = desk.world.paths.scratch.appending(path: "g1/notes/t1.md")
        let writer = try #require(desk.sent("t3").first)
        #expect(writer.prompt.contains("`docs/research.md` was never saved, so use the notes for it"))
        #expect(writer.prompt.contains("notes with sources: `\(notes.path)`"))
        #expect(try String(contentsOf: notes, encoding: .utf8).contains("80 facts, https://example.com/a"))
    }
}

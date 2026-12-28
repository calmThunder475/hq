import Foundation
import GRDB
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// Owner change 23, from the folder picker to Merge, on scripted employees.
@Suite("The owner's projects in the office", .serialized)
struct OwnerProjectsTests {
    @Test func addingACodeProjectEndsInABriefAndChangesNothing() async throws {
        let sample = try await SampleProject.make()
        let office = sample.office
        let before = try sample.snapshot(sample.app)
        let offer = try await office.offer(sample.app)
        #expect(offer.name == "Notes app" && offer.look.kind == .git && offer.estimate >= 250_000)
        #expect(try await office.projectPages().isEmpty, "looking at a folder grants nothing")
        #expect(throws: HQGitError.self) { try office.git.uncommitted(in: sample.app) }

        let name = try await sample.add(sample.app)
        let page = try #require(try await office.projectPages().first)
        #expect(page.access == .readOnly && page.name == name)
        #expect(page.brief?.failingTests.count == 2 && page.brief?.lastWork == "the login screen")
        #expect(page.brief?.files == ["README.md", "Sources/Login.swift"], "what was read, not what was claimed")
        #expect(page.brief?.madeAt != nil)
        #expect(try sample.snapshot(sample.app) == before)
        #expect(try sample.hqKnows(SampleProject.secret).isEmpty)
        // The look closed itself: nothing on the board, nothing to merge, no copy left.
        let look = try #require(try office.store.read { db in try GoalRecord.fetchAll(db) }.first)
        #expect(look.purpose == .onboarding && look.state == .discarded)
        #expect(look.budget.tokens == offer.estimate * 2)
        #expect(try FileManager.default.contentsOfDirectory(atPath: office.setup.paths.repos.path).isEmpty)
        #expect(try await office.snapshot().items.isEmpty)
        await sample.rig.tearDown()
    }

    @Test func aFolderOfDocumentsGetsABriefToo() async throws {
        let sample = try await SampleProject.make()
        let before = try sample.snapshot(sample.papers)
        _ = try await sample.add(sample.papers)
        let page = try #require(try await sample.office.projectPages().first)
        #expect(page.kind == .folder && page.leftOut == 1)
        #expect(page.brief?.halfDone == ["Day 2"] && page.brief?.files == ["plan.md"])
        #expect(try sample.snapshot(sample.papers) == before)
        #expect(try sample.hqKnows(SampleProject.secret).isEmpty)
        await sample.rig.tearDown()
    }

    @Test func aCommitFromOutsideIsNoticedOnceItsQuiet() async throws {
        let sample = try await SampleProject.make()
        let office = sample.office
        let name = try await sample.add(sample.app)
        func looks() throws -> Int {
            try office.store.read { db in try GoalRecord.filter(Column("purpose") == "onboarding").fetchCount(db) }
        }
        let start = Date.now
        await office.checkProjects(now: start)
        await office.checkProjects(now: start.addingTimeInterval(1_000))
        #expect(try looks() == 1, "nothing changed, nothing is used")
        try sample.write("more\n", sample.app.appending(path: "Sources/More.swift"))
        try sample.commit("more")
        await office.checkProjects(now: start.addingTimeInterval(2_000))
        #expect(try looks() == 1, "a fresh change settles first")
        #expect(try await office.projectPages().first?.stage == .changed)
        await office.checkProjects(now: start.addingTimeInterval(2_100))
        #expect(try looks() == 1, "a look every quarter of an hour")
        await office.checkProjects(now: start.addingTimeInterval(3_000))
        try await sample.wait { try looks() == 2 }
        try await sample.looked(name)
        let folder = try #require(try office.store.projectFolder(name))
        #expect(folder.briefed == folder.seen)
        await sample.rig.tearDown()
    }

    @Test func foldersThatAreNoProjectAreRefused() async throws {
        let sample = try await SampleProject.make()
        let (office, setup) = (sample.office, sample.office.setup)
        try FileManager.default.createDirectory(
            at: setup.home.appending(path: ".ssh"), withIntermediateDirectories: true)
        await #expect(throws: ProjectProblem.hqsOwn) { try await office.offer(setup.paths.repos) }
        await #expect(throws: ProjectProblem.tooWide("home")) { try await office.offer(setup.home) }
        await #expect(throws: ProjectProblem.secrets) { try await office.offer(setup.home.appending(path: ".ssh")) }
        await #expect(throws: ProjectProblem.notAFolder) {
            try await office.offer(sample.app.appending(path: "README.md"))
        }
        let name = try await sample.add(sample.app)
        await #expect(throws: ProjectProblem.already(name)) { try await office.offer(sample.app) }
        #expect(Office.freeName("default", taken: []) == "Project")
        #expect(Office.freeName("A", taken: ["A", "A 2"]) == "A 3")
        await sample.rig.tearDown()
    }

    @Test func removingAProjectForgetsItAndLeavesTheFolder() async throws {
        let sample = try await SampleProject.make()
        let before = try sample.snapshot(sample.app)
        let name = try await sample.add(sample.app, .work)
        #expect(try sample.office.store.projectFolder(name)?.bookmark != nil)
        try await sample.office.removeProject(name)
        #expect(try await sample.office.projectPages().isEmpty)
        #expect(throws: HQGitError.self) { try sample.office.git.uncommitted(in: sample.app) }
        #expect(try sample.snapshot(sample.app) == before)
        await sample.rig.tearDown()
    }

}

/// Goals in the owner's projects.
extension OwnerProjectsTests {
    static func plan(_ first: String, understood: String?) throws -> String {
        var plan = Plan(
            size: .small, ui: false,
            tasks: [
                PlanTask(
                    id: "b1", role: "backend-developer", title: first, instructions: "Do it.",
                    doneWhen: [.file("Sources/Login.swift")], phase: .build, touches: ["Sources/**"]),
                PlanTask(
                    id: "review", role: "tech-lead", title: "Review", instructions: "Review it.", dependsOn: ["b1"],
                    doneWhen: [.review("ok")], phase: .review),
                PlanTask(
                    id: "test", role: "qa-engineer", title: "Test", instructions: "Test it.", dependsOn: ["review"],
                    doneWhen: [.review("ok")], phase: .test),
            ])
        plan.understood = understood
        return "```json\n" + (String(bytes: try JSONEncoder().encode(plan), encoding: .utf8) ?? "") + "\n```"
    }

    static let understood = "Last work was on the login screen; 2 tests fail."

    static func goalRuns(asksForSecret: Bool = false) throws -> [Scenario.Script] {
        let work = Scenario.Match(purpose: .work, task: "b1")
        var first = TwoTaskGoal.script(work, write: .init(path: "Sources/Login.swift", text: "fixed\n"), reply: "Done.")
        var runs = [
            TwoTaskGoal.script(
                .init(purpose: .plan, attempt: 1), reply: try plan("Finish the login screen", understood: understood)),
            TwoTaskGoal.script(
                .init(purpose: .plan, attempt: 2), reply: try plan("Fix the failing tests", understood: understood)),
        ]
        if asksForSecret {
            first.steps.insert(
                Scenario.Step(atMs: 50, decide: .init(tool: "Read", input: ["file_path": "{{cwd}}/.env"])), at: 3)
            first.match.resume = false
            var again = first
            again.match.resume = true
            runs += [first, again]
        } else {
            runs.append(first)
        }
        return runs
    }

    func ready(_ sample: SampleProject, _ goal: String) async throws {
        try await sample.wait { try sample.office.store.goal(goal)?.state == .readyToMerge }
    }

    /// Every rule at once: tests first, a private file by the owner's yes, uncommitted work, Merge with a backup.
    @Test func goingOnFixesTheTestsFirstAndMergesOnlyOnTheClick() async throws {
        let sample = try await SampleProject.make(try Self.goalRuns(asksForSecret: true))
        let office = sample.office
        let name = try await sample.add(sample.app, .work)
        try sample.write("draft\n", sample.app.appending(path: "Draft.md"))
        #expect(await office.uncommitted(in: name) == 1)
        let before = try sample.snapshot(sample.app)
        let goal = try await office.startGoal(
            title: "Continue where I left off", prompt: "Go on.", project: name)
        try await sample.wait { try office.store.goal(goal)?.state == .awaitingApproval }
        let summary = try #require(try await office.goals().first { $0.id == goal })
        #expect(summary.understood == Self.understood && summary.project == name)
        #expect(summary.tasks.first?.title == "Fix the failing tests", "the first plan was sent back")
        try await office.approvePlan(goal)

        try await sample.wait { try await office.snapshot().approvals.count == 1 }
        let asked = try #require(try await office.snapshot().approvals.first)
        #expect(asked.leftOut == "HQ left .env out of its copy, because it looks like a file with keys or passwords")
        #expect(asked.pattern == nil && asked.headline.hasSuffix("asks for a private file"))
        try await office.answer(approval: asked.id, .allowOnce)
        try await ready(sample, goal)
        #expect(try sample.snapshot(sample.app) == before, "nothing changes before Merge")
        #expect(try sample.hqKnows(SampleProject.secret).isEmpty, "gone from the copy, and in no log")

        let look = try await office.mergeLook(goal)
        #expect(look.canMergeInto && look.branch == "main" && look.files == 1)
        #expect(try await office.merge(goal, way: .into("main")) == .merged)
        let after = try sample.snapshot(sample.app)
        #expect(after["Sources/Login.swift"] == Data("fixed\n".utf8))
        #expect(after["Draft.md"] == Data("draft\n".utf8) && after[".env"] == before[".env"])
        let backup = office.setup.paths.backups.appending(path: "\(goal)/attempt-1/files/Sources/Login.swift")
        #expect(try Data(contentsOf: backup) == before["Sources/Login.swift"])
        #expect(try await office.goals().first { $0.id == goal }?.stateLine == "Merged into main")
        #expect(try await office.folder(of: goal)?.lastPathComponent == "Notes app")
        // A merged goal refreshes the brief.
        try await sample.wait {
            try office.store.read { db in try GoalRecord.filter(Column("purpose") == "onboarding").fetchCount(db) } == 2
        }
        try await sample.looked(name)
        await sample.rig.tearDown()
    }

    @Test func readOnlyKeepsTheWorkInHQsCopyAndDiscardLeavesNoTrace() async throws {
        let sample = try await SampleProject.make(try Self.goalRuns())
        let office = sample.office
        let name = try await sample.add(sample.app)
        let before = try sample.snapshot(sample.app)
        let goal = try await office.startGoal(title: "Continue where I left off", prompt: "Go on.", project: name)
        try await sample.wait { try office.store.goal(goal)?.state == .awaitingApproval }
        try await office.approvePlan(goal)
        try await ready(sample, goal)
        #expect(try await office.mergeLook(goal).access == .readOnly)
        await #expect(throws: HQGitError.self) { try await office.merge(goal, way: .branch) }
        #expect(try office.store.goal(goal)?.state == .readyToMerge)
        try await office.discard(goal)
        #expect(try sample.snapshot(sample.app) == before)
        await sample.rig.tearDown()
    }

    @Test func newerCommitsComeInOnHQsSideFirst() async throws {
        let sample = try await SampleProject.make(try Self.goalRuns())
        let office = sample.office
        let name = try await sample.add(sample.app, .work)
        let goal = try await office.startGoal(title: "Continue where I left off", prompt: "Go on.", project: name)
        try await sample.wait { try office.store.goal(goal)?.state == .awaitingApproval }
        try await office.approvePlan(goal)
        try await ready(sample, goal)
        try sample.write("newer\n", sample.app.appending(path: "Other.md"))
        try sample.commit("newer")
        #expect(try await office.mergeLook(goal).behind == 1)
        await #expect(throws: HQGitError.behind(1)) { try await office.merge(goal, way: .into("main")) }
        #expect(try await office.bringInOwnersCommits(goal) == CatchUp())
        #expect(try await office.mergeLook(goal).canMergeInto)
        #expect(try await office.merge(goal, way: .branch) == .merged)
        #expect(
            try await office.goals().first { $0.id == goal }?.stateLine.hasPrefix("In your project as the branch hq/")
                == true)
        await sample.rig.tearDown()
    }

    @Test func theCEOMayAskOneQuestionBeforeItPlans() async throws {
        let question = """
            ```hq-question
            {"question": "2 tests fail and the login screen is half done. Which first?", \
            "options": [{"label": "The tests"}, {"label": "The screen"}], "recommended": "The tests"}
            ```
            """
        let runs =
            [TwoTaskGoal.script(.init(purpose: .plan, attempt: 1), reply: question)]
            + [
                TwoTaskGoal.script(
                    .init(purpose: .plan), reply: try Self.plan("Fix the failing tests", understood: Self.understood))
            ]
        let sample = try await SampleProject.make(runs)
        let office = sample.office
        let name = try await sample.add(sample.app)
        let goal = try await office.startGoal(title: "Continue", prompt: "Go on.", project: name)
        try await sample.wait { try await office.questions().count == 1 }
        let card = try #require(try await office.questions().first)
        #expect(card.heading == "The CEO has a question before it plans")
        #expect(card.options == ["The tests", "The screen"])
        try await office.answer(question: card.id, "The tests")
        try await sample.wait { try office.store.goal(goal)?.state == .awaitingApproval }
        #expect(try await office.questions().isEmpty)
        await sample.rig.tearDown()
    }

    @Test func aPlainFolderGetsItsFilesBackOnMerge() async throws {
        let work = TwoTaskGoal.script(
            .init(purpose: .work, task: "b1"), write: .init(path: "plan.md", text: "Day 2: Florence\n"), reply: "Done.")
        var plan = try Self.plan("Write day 2", understood: "Day 2 is empty.")
        plan = plan.replacingOccurrences(of: "Sources\\/Login.swift", with: "plan.md")
            .replacingOccurrences(of: "Sources\\/**", with: "plan.md")
        let sample = try await SampleProject.make([TwoTaskGoal.script(.init(purpose: .plan), reply: plan), work])
        let office = sample.office
        let name = try await sample.add(sample.papers, .work)
        let goal = try await office.startGoal(title: "Write day 2", prompt: "Write it.", project: name)
        try await sample.wait { try office.store.goal(goal)?.state == .awaitingApproval }
        try await office.approvePlan(goal)
        try await ready(sample, goal)
        // The owner changed the same file: shown, never overwritten.
        let file = sample.papers.appending(path: "plan.md"), old = try Data(contentsOf: file)
        try sample.write("mine\n", file)
        #expect(try await office.mergeLook(goal).conflicts == ["plan.md"])
        #expect(try await office.merge(goal, way: .branch) == .conflicts(["plan.md"]))
        #expect(try Data(contentsOf: file) == Data("mine\n".utf8))
        try old.write(to: file)
        #expect(try await office.merge(goal, way: .branch) == .merged)
        #expect(try Data(contentsOf: file) == Data("Day 2: Florence\n".utf8))
        #expect(try await office.goals().first { $0.id == goal }?.stateLine == "Merged into your folder")
        await sample.rig.tearDown()
    }
}

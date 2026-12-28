import AppKit
import HQGit
import HQModel
import HQOrchestrator
import HQRuntime
import SwiftUI
import Testing

@testable import HQ

/// The Projects page, the sheet that adds one and the Merge sheet (owner change 23), on made-up projects.
@Suite("Projects")
@MainActor
struct ProjectViewsTests {
    /// What the sample projects' employees would find.
    static let brief = ProjectBrief(
        what: "A small notes app for the Mac. It keeps notes in one file and will sync them once you can log in.",
        stack: ["Swift 6", "SwiftUI", "SQLite"],
        commands: [
            .init(name: "Build", command: "swift build"), .init(name: "Run", command: "swift run Notes"),
            .init(name: "Test", command: "swift test"),
        ],
        lastWork: "The login screen, on the branch login",
        finished: ["Writing, searching and deleting notes", "Export to Markdown"],
        halfDone: [
            "The login screen: the form is there, but nothing checks the password", "The sync API has no tests",
        ],
        problems: ["The build warns about two old macOS calls"],
        next: ["Fix the two login tests", "Finish the login screen", "Write tests for the sync API"],
        failingTests: ["LoginTests.wrongPassword", "LoginTests.emptyPassword"],
        files: ["README.md", "Package.swift", "Sources/Notes/Login.swift", "Tests/NotesTests/LoginTests.swift"],
        madeAt: Date.now.addingTimeInterval(-1200))

    static let projects = [
        ProjectPage(
            name: "Notes app", path: NSHomeDirectory() + "/Developer/Notes app", kind: .git, access: .work, leftOut: 3,
            brief: brief, stage: .ready),
        ProjectPage(
            name: "Trip to Italy", path: NSHomeDirectory() + "/Documents/Trip to Italy", kind: .folder,
            access: .readOnly,
            brief: ProjectBrief(
                what: "Plans for a week in Italy: a day plan, a budget and a packing list.",
                halfDone: ["Day 4 and day 5 are empty"], next: ["Plan day 4 in Florence"],
                files: ["Budget.csv", "Day plan.md", "Packing.md"], madeAt: .now.addingTimeInterval(-90_000)),
            stage: .changed),
        ProjectPage(
            name: "Shop website", path: NSHomeDirectory() + "/Developer/shop", kind: .git, access: .readOnly,
            stage: .reading),
    ]

    static let offer = ProjectOffer(
        folder: URL(filePath: NSHomeDirectory() + "/Developer/Notes app"), name: "Notes app",
        look: FolderLook(kind: .git, files: 148, bytes: 2_300_000, leftOut: 3, uncommitted: 2, branch: "login"),
        estimate: 1_050_000)

    static let goal: GoalSummary = {
        var goal = GoalSummary(
            id: "g1", title: "Finish the login screen", state: .readyToMerge, report: "# Done", done: 5, planned: 5,
            problem: nil)
        goal.project = "Notes app"
        return goal
    }()

    static func look(_ change: (inout MergeLook) -> Void = { _ in }) -> MergeLook {
        var look = MergeLook(kind: .git, access: .work, files: 6, branch: "login", goalBranch: "hq/login-3f2a/main")
        change(&look)
        return look
    }

    static func model() -> AppModel {
        let model = AppModel()
        model.projects = projects
        return model
    }

    @Test("a project says how it stands in words, not only in colour")
    func lines() {
        #expect(Self.projects[0].line.hasPrefix("Read ") && Self.projects[0].shortPath == "~/Developer/Notes app")
        #expect(Self.projects[1].line == "Changed since the brief. HQ reads it again soon.")
        #expect(Set(Self.projects.map(\.symbol)).count == 3)
        #expect(AddProjectSheet.reads(Self.offer.look) == "148 files, 2.3 MB, on login")
        #expect(AddProjectSheet.tokens(600_000) == "600K")
    }

    @Test("the page shows the first project until one is chosen, and a removed one gives way")
    func chosen() {
        let model = Self.model()
        #expect(model.projectOnPage?.name == "Notes app")
        model.projectShown = "Trip to Italy"
        #expect(model.projectOnPage?.name == "Trip to Italy")
        model.projects.remove(at: 1)
        #expect(model.projectOnPage?.name == "Notes app")
        #expect(AppModel().projectOnPage == nil)
    }

    @Test("a next step opens New goal in its project with the words filled in")
    func nextStep() {
        let model = Self.model()
        model.newGoal(in: "Notes app", "Fix the two login tests", "Do it.")
        #expect(model.showNewGoal)
        #expect(model.goalDraft == GoalDraft(title: "Fix the two login tests", prompt: "Do it.", project: "Notes app"))
    }

    @Test("what testing again found is said plainly")
    func caughtUp() {
        #expect(MergeSheet.line(CatchUp(checks: 2)) == "Your newer work is in, and the tests pass.")
        #expect(MergeSheet.line(CatchUp()).contains("no tests"))
        #expect(MergeSheet.line(CatchUp(checks: 2, failures: ["swift test"])).hasSuffix("fails now: swift test"))
    }

    @Test("every page and sheet has a size to draw")
    func draws() {
        let model = Self.model()
        let views: [AnyView] =
            [
                AnyView(ProjectsPage(model: model).frame(width: 900, height: 700)),
                AnyView(ProjectsPage(model: AppModel()).frame(width: 900, height: 700)),
                AnyView(AddProjectSheet(offer: Self.offer, model: model)),
                AnyView(MergeSheet(goal: Self.goal, model: model, look: Self.look())),
                AnyView(MergeSheet(goal: Self.goal, model: model, look: Self.look { $0.access = .readOnly })),
            ]
        for view in views {
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.height > 200)
        }
    }
}

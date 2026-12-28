import Foundation
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator

@testable import HQRuntime

/// Two made-up projects of an owner's: a small app with a half-done login and failing tests, and a folder of documents.
/// Employees are scripted; no model runs.
struct SampleProject {
    static let secret = "sk-sample-NEVER-SHOWN"
    let rig: OfficeRig
    let app: URL
    let papers: URL
    let git: Git

    var office: Office { rig.office }

    /// `runs` go before the look's own scripts.
    static func make(_ runs: [Scenario.Script] = []) async throws -> SampleProject {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        let claude = try OfficeRig.standIn(in: bin, version: "2.1.353")
        let all = runs + looks
        let rig = try OfficeRig(claude: claude, staff: EvalTests.repo) { try TwoTaskGoal.scripted(all, paths: $0) }
        let owner = rig.root.appending(path: "owner")
        let sample = SampleProject(
            rig: rig, app: owner.appending(path: "Notes app"), papers: owner.appending(path: "Trip"),
            git: Git(redactor: Redactor(), emptyHooks: rig.office.setup.paths.emptyHooks))
        try sample.fill()
        try await rig.office.launch()
        try? FileManager.default.removeItem(at: bin)
        return sample
    }

    func write(_ text: String, _ file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func commit(_ message: String) throws {
        try git.runInOwnerRepo(["add", "-A"], in: app)
        try git.runInOwnerRepo(["commit", "-q", "-m", message], in: app)
    }

    private func fill() throws {
        try write("# Notes\nA notes app.\n", app.appending(path: "README.md"))
        try write("// TODO: check the password\nstruct Login {}\n", app.appending(path: "Sources/Login.swift"))
        try write("test\n", app.appending(path: "Tests/LoginTests.swift"))
        try write(".env\n", app.appending(path: ".gitignore"))
        try write("API=\(Self.secret)\n", app.appending(path: ".env"))
        for arguments in [
            ["init", "-q", "-b", "main"], ["config", "user.name", "Owner"],
            ["config", "user.email", "owner@example.invalid"], ["config", "commit.gpgsign", "false"],
        ] { try git.runInOwnerRepo(arguments, in: app) }
        try commit("Start the login screen")
        try write("# Trip\nDay 1: Rome\nDay 2: (to write)\n", papers.appending(path: "plan.md"))
        try write("\(Self.secret)\n", papers.appending(path: "passwords.txt"))
    }

    static let brief = ProjectBrief(
        what: "A notes app.", stack: ["Swift"], commands: [.init(name: "Test", command: "swift test")],
        lastWork: "the login screen", halfDone: ["The login screen"], next: ["Fix the login tests"],
        failingTests: ["LoginTests.testPassword", "LoginTests.testEmpty"], files: ["README.md", ".env"])

    static func block(_ brief: ProjectBrief) -> String {
        "Done.\n```hq-brief\n" + (String(bytes: (try? JSONEncoder().encode(brief)) ?? Data(), encoding: .utf8) ?? "")
            + "\n```"
    }

    static func reads(_ match: Scenario.Match, _ files: [String], reply: String) -> Scenario.Script {
        var script = TwoTaskGoal.script(match, reply: reply)
        let steps = files.enumerated().map { index, file in
            Scenario.Step(
                atMs: 60 + index, decide: .init(tool: "Read", input: ["file_path": .string("{{cwd}}/\(file)")]))
        }
        script.steps.insert(contentsOf: steps, at: script.steps.count - 1)
        return script
    }

    static let looks = [
        TwoTaskGoal.script(.init(task: "check"), reply: "It builds. LoginTests.testPassword fails."),
        reads(
            .init(task: "brief", role: "tech-lead"), ["README.md", "Sources/Login.swift"], reply: block(brief)),
        reads(
            .init(task: "brief"), ["plan.md"],
            reply: block(ProjectBrief(what: "Plans for a trip.", halfDone: ["Day 2"], next: ["Write day 2"]))),
    ]

    func add(_ folder: URL, _ access: ProjectAccess = .readOnly) async throws -> String {
        let name = try await office.addProject(try await office.offer(folder), access: access)
        try await looked(name)
        return name
    }

    /// Waits until HQ has no open look at the project.
    func looked(_ name: String) async throws {
        try await wait { try await office.projectPages().first { $0.name == name }?.stage == .ready }
    }

    func wait(_ done: () async throws -> Bool) async throws {
        for _ in 0..<600 {
            if try await done() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        struct TooLong: Error { var goals: [String] }
        let goals = try await office.goals().map { goal in
            let tasks = goal.tasks.map { "\($0.id) \($0.state) \($0.detail ?? "")" }
            return "\(goal.title): \(goal.stateLine) \(goal.problem ?? "") \(tasks)"
        }
        throw TooLong(goals: goals + (try await office.questions().map(\.text)))
    }

    /// Everything under HQ's own folders, and its database, as text.
    func hqKnows(_ text: String) throws -> [String] {
        let root = office.setup.paths.dataRoot.deletingLastPathComponent()
        return ["d", "w"].flatMap { part -> [String] in
            let folder = root.appending(path: part)
            let walker = FileManager.default.enumerator(atPath: folder.path)
            var found: [String] = []
            while let path = walker?.nextObject() as? String {
                // git's packed copies of the commits stay out of every employee's reach.
                guard !path.contains("/.git/"), let data = try? Data(contentsOf: folder.appending(path: path)),
                    data.range(of: Data(text.utf8)) != nil
                else { continue }
                found.append(path)
            }
            return found
        }
    }

    func snapshot(_ folder: URL) throws -> [String: Data] {
        var all: [String: Data] = [:]
        let walker = FileManager.default.enumerator(atPath: folder.path)
        while let path = walker?.nextObject() as? String {
            if walker?.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                all[path] = try Data(contentsOf: folder.appending(path: path))
            }
        }
        return all
    }
}

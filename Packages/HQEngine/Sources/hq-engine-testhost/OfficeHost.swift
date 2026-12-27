import Foundation
import HQAdapters
import HQModel
import HQOrchestrator
import HQRuntime
import HQStore

/// `--office CLAUDE`: the office as the app opens it, with every run on the fake adapter. The first launch gives it
/// goal g1; a later one only launches, as the app does, and nothing here moves the goal. `CLAUDE` is a stand-in that
/// answers `--version`.
func runOffice(paths: HQPaths, claude: URL, adapter: any AgentAdapter, store: HQStore) async throws {
    var setup = OfficeSetup(
        paths: paths, home: paths.dataRoot.appending(path: "home"), environment: ["PATH": "/usr/bin:/bin"],
        hook: URL(filePath: "/usr/bin/false"), claudeOverride: claude)
    setup.loginShell = { nil }
    setup.authStatus = { _ in #"{"loggedIn":true}"# }
    setup.modelList = { _ in nil }
    setup.answers = { adapter.start($0, gate: $1) }
    setup.config.timeouts = Timeouts.standard.scaled(by: 0.05)
    let isNew = try store.goal("g1") == nil
    let office = try Office(setup)
    let report = try await office.launch()
    print("RECOVERED resuming=\(report.resuming.joined(separator: ","))")
    if isNew {
        try await office.orchestrator.createGoal(
            id: "g1", title: "Recovery test", prompt: "Write the files.", kind: .none)
        Task { await office.kick("g1") }
    }
    for _ in 0..<900 {
        if try store.goal("g1")?.state == .readyToMerge { return print("PROGRESS ready") }
        try await SystemClock().sleep(for: .milliseconds(50))
    }
    let states = try store.tasks(goal: "g1").map { "\($0.id)=\($0.state)(\($0.blockedReason ?? ""))" }
    print("PROGRESS stuck \(states.joined(separator: " "))")
}

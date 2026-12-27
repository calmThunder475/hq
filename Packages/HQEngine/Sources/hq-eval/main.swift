import Foundation
import HQModel
import HQRuntime

// Runs the eval set on the real CLI (M4): `scripts/eval --smoke|--full [--compare] [--confirm-quota]`. Without
// --confirm-quota it only prints what it would use. --compare runs every goal twice, with the model router and with
// everything on Large. Every goal runs in a fresh HQ root under ~/HQ/scratch/evals/, in eval mode, so no goal can
// use a folder of the owner's.

let arguments = Array(CommandLine.arguments.dropFirst())
func value(_ flag: String) -> String? {
    arguments.firstIndex(of: flag).flatMap { arguments.index(after: $0) < arguments.endIndex ? arguments[$0 + 1] : nil }
}
let repo = URL(filePath: value("--repo") ?? FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
let full = arguments.contains("--full")
let compare = arguments.contains("--compare")
guard full || arguments.contains("--smoke") else {
    print("usage: scripts/eval --smoke|--full [--compare] [--confirm-quota]")
    exit(64)
}
let all = try EvalGoal.load(repo.appending(path: "Evals/goals"))
let goals = full ? all : all.filter(\.smoke)
print(compare ? EvalComparison.quotaNote(goals) : EvalScorer.quotaNote(goals))
guard arguments.contains("--confirm-quota") else {
    print("Nothing ran. Add --confirm-quota to run it.")
    exit(2)
}
let environment = ProcessInfo.processInfo.environment.merging(["HQ_EVAL": "1"]) { $1 }
let formatter = ISO8601DateFormatter()
formatter.formatOptions = [.withFullDate]
let date = formatter.string(from: SystemClock().now())
let stamp = "\(date)-\(UUID().uuidString.prefix(6).lowercased())"
let home = FileManager.default.homeDirectoryForCurrentUser
let root = home.appending(path: "HQ/scratch/evals/\(stamp)", directoryHint: .isDirectory)
let hook = URL(filePath: CommandLine.arguments[0]).deletingLastPathComponent().appending(path: "hq-hook-dev")
let results = repo.appending(path: "Evals/results/\(stamp)", directoryHint: .isDirectory)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

/// One office, one mode, all the goals; its results are saved before the next one starts.
@MainActor func run(_ mode: RouterSettings.Mode, _ name: String) async throws -> [EvalScore] {
    let folder = root.appending(path: name, directoryHint: .isDirectory)
    let paths = HQPaths(dataRoot: folder.appending(path: "data"), workRoot: folder.appending(path: "work"))
    var setup = OfficeSetup(paths: paths, environment: environment, hook: hook, staffSource: repo)
    setup.routing = mode
    let office = try Office(setup)
    try await office.launch()
    if let reason = await office.pauseReason {
        print("The office isn't ready: \(reason)")
        await office.shutDown()
        exit(1)
    }
    let scores = try await EvalRunner(orchestrator: office.orchestrator, store: office.store).run(goals, prefix: "eval")
    await office.shutDown()
    try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
    try encoder.encode(scores).write(to: results.appending(path: "\(name).json"))
    let summary = EvalScorer.summary(scores, date: date)
    try summary.write(
        to: results.appending(path: compare ? "\(name).md" : "summary.md"), atomically: true, encoding: .utf8)
    print(summary)
    return scores
}

let routed = try await run(.routed, compare ? "router" : "results")
if compare {
    let comparison = EvalComparison(router: routed, allLarge: try await run(.allLarge, "all-large"))
    let summary = comparison.summary(date: date)
    try summary.write(to: results.appending(path: "comparison.md"), atomically: true, encoding: .utf8)
    print(summary)
}
print("Results: \(results.path)\nThe goals' folders: \(root.path)")

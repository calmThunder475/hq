import Foundation
import HQAdapters
import HQCanary
import HQModel

// hq-canary: the CLI version canary and the fixture recorder, for the owner's terminal. Both use the owner's
// Claude subscription, so both refuse without --confirm. They run only in HQ's scratch folder, never in a project.
let usage = """
    Usage: hq-canary run --confirm
           hq-canary record --confirm --fixtures <Packages/HQEngine/Tests/Fixtures>

    run      runs the canary on the installed claude and saves the result for its version
    record   re-runs the canary's two runs and writes their redacted streams under the fixtures folder;
             refuses unless the saved canary for this claude version passed

    Exit codes: 0 passed or recorded, 1 a check failed or recording was refused, 2 usage error.
    """

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first, ["run", "record"].contains(command) else { fail(usage, code: 2) }
guard arguments.contains("--confirm") else {
    fail("hq-canary \(command) uses \(CLICanary.expectedUse). Run it again with --confirm to go ahead.", code: 2)
}
var fixtures: URL?
if command == "record" {
    guard let index = arguments.firstIndex(of: "--fixtures"), index + 1 < arguments.count else { fail(usage, code: 2) }
    fixtures = URL(filePath: arguments[index + 1])
}

let environment = ProcessInfo.processInfo.environment
let home = FileManager.default.homeDirectoryForCurrentUser
let paths = HQPaths.resolve()
guard let cli = CLIDiscovery.locate(override: environment["HQ_CLAUDE"].map { URL(filePath: $0) }, home: home)
else { fail("HQ-CANARY-001: claude not found. Install Claude Code, or set HQ_CLAUDE to its path.", code: 1) }
guard let version = CLIDiscovery.version(of: cli) else { fail("HQ-CANARY-001: \(cli.path) --version failed.", code: 1) }
let hook =
    Bundle.main.executableURL?.deletingLastPathComponent().appending(path: "hq-hook-dev")
    ?? URL(filePath: "hq-hook-dev")
let stamp = Int(SystemClock().now().timeIntervalSince1970)
let folder = paths.scratch.appending(path: "canary-\(stamp)", directoryHint: .isDirectory)
var canary = CLICanary(
    cli: cli, hook: hook, folder: folder, socket: paths.run.appending(path: "canary.sock"),
    baseEnvironment: ClaudeCodeAdapter.baseEnvironment(from: environment, path: nil))
let store = CanaryStore(paths: paths)
let previous = store.load(version: version)
if command == "record" { canary.rawStreamFolder = folder.appending(path: "raw", directoryHint: .isDirectory) }

print("claude \(version) at \(cli.path); canary folder \(folder.path)")
let report = try await canary.run(version: version)
for check in report.checks { print("  \(check.passed ? "ok  " : "FAIL") \(check.name.rawValue): \(check.detail)") }
if command == "run" {
    try store.save(report)
    exit(report.passed ? 0 : 1)
}
do {
    // Recording needs an earlier passing canary for this version and this run passing too.
    guard previous?.passed == true else { throw FixtureRecorder.RecordError.canaryNotPassed(version) }
    let help = Command.output(cli.path, ["--help"]) ?? ""
    let recorder = FixtureRecorder(
        fixtures: fixtures ?? URL(filePath: "."),
        normaliser: FixtureNormaliser(home: home.path, user: NSUserName()))
    let written = try recorder.record(
        version: version, report: report, raw: folder.appending(path: "raw"), help: help)
    print("recorded \(written.path)")
} catch {
    fail("\(error)", code: 1)
}

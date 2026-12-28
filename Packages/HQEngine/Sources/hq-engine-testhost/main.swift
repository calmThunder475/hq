// hq-engine-testhost: runs goal g1 on the FakeAdapter so the recovery tests can SIGKILL it at a chosen state and
// relaunch it on the same roots. Test-only; the app never links it.
import Darwin
import Foundation
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport

setvbuf(stdout, nil, _IOLBF, 0)

struct Options {
    var values: [String: String] = [:]
    var flags: Set<String> = []

    init(_ arguments: [String]) {
        var index = 1
        while index < arguments.count {
            let key = arguments[index]
            if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") {
                values[key] = arguments[index + 1]
                index += 2
            } else {
                flags.insert(key)
                index += 1
            }
        }
    }

    subscript(key: String) -> String? { values[key] }
}

func say(_ line: String) { print(line) }

func hang() async -> Never {
    while true { try? await SystemClock().sleep(for: .seconds(3600)) }
}

/// Virtual time, except that with `--checkpoint asleep` a long sleep (a usage-limit wait) reports and hangs.
final class HostClock: EngineClock {
    let inner = ImmediateClock()
    let hangOnLongSleep: Bool

    init(hangOnLongSleep: Bool) { self.hangOnLongSleep = hangOnLongSleep }

    func now() -> Date { inner.now() }

    func sleep(until deadline: Date) async throws {
        if hangOnLongSleep, deadline.timeIntervalSince(inner.now()) > 600 {
            say("CHECKPOINT asleep")
            await hang()
        }
        try await inner.sleep(until: deadline)
    }
}

/// Plays the fake run, and for one (purpose, task) stands in for a real CLI: it spawns a process group (a shell
/// with a background grandchild), forwards events up to `system/init`, waits until HQ has stored the process
/// and the session, says CHECKPOINT and never finishes.
final class CheckpointAdapter: AgentAdapter {
    let inner: any AgentAdapter
    let purpose: RunPurpose
    let task: String
    let store: HQStore

    init(inner: any AgentAdapter, purpose: RunPurpose, task: String, store: HQStore) {
        self.inner = inner
        self.purpose = purpose
        self.task = task
        self.store = store
    }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        guard request.purpose == purpose, request.task == task,
            let child = try? ProcessGroup.spawn("/bin/sh", arguments: ["-c", "sleep 120 & sleep 120"])
        else { return inner.start(request, gate: gate) }
        let run = inner.start(request, gate: gate)
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        let store = store
        Task {
            for await event in run.events {
                continuation.yield(event)
                if case .initialized = event { break }
            }
            while true {
                let stored = try? store.read { db in
                    try Int.fetchOne(
                        db,
                        sql: "SELECT COUNT(*) FROM sessions WHERE pid = ? AND cli_session_id IS NOT NULL",
                        arguments: [Int(child.pid)])
                }
                if stored == 1 { break }
                try? await SystemClock().sleep(for: .milliseconds(20))
            }
            say("CHECKPOINT \(self.purpose.rawValue) \(child.pid) \(child.pgid)")
        }
        return AgentRun(sessionID: run.sessionID, events: events, process: child) { run.stop() }
    }
}

let options = Options(CommandLine.arguments)
guard let data = options["--data"], let work = options["--work"] else {
    say("usage: hq-engine-testhost --data DIR --work DIR (--scenario NAME | --scenario-file PATH) [...]")
    exit(64)
}
let paths = HQPaths(dataRoot: URL(filePath: data), workRoot: URL(filePath: work))
try paths.createFolders()
let checkpoint = options["--checkpoint"]
let clock = HostClock(hangOnLongSleep: checkpoint == "asleep")
let store = try HQStore.open(paths: paths, clock: clock)
let git = HQGit(paths: paths, redactor: Redactor())
let scenario =
    try options["--scenario-file"].map { try Scenario.load(URL(filePath: $0)) }
    ?? Scenario.bundled(options["--scenario"] ?? "happy")
var adapter: any AgentAdapter = FakeAdapter(scenario: scenario, clock: clock, redactor: Redactor(), git: git.git)
if let checkpoint, case let parts = checkpoint.split(separator: ":"), parts.count == 2,
    let purpose = RunPurpose(rawValue: String(parts[0]))
{
    adapter = CheckpointAdapter(inner: adapter, purpose: purpose, task: String(parts[1]), store: store)
}
var config = OrchestratorConfig()
// Short grace periods: the stand-in shell's background children ignore SIGINT, as non-interactive shells do.
config.timeouts = Timeouts.standard.scaled(by: 0.05)
if let claude = options["--office"] {
    try await runOffice(paths: paths, claude: URL(filePath: claude), adapter: adapter, store: store)
    exit(0)
}
let orchestrator = Orchestrator(store: store, git: git, adapter: adapter, clock: clock, config: config)

if try store.goal("g1") == nil {
    try await orchestrator.createGoal(
        id: "g1", title: "Recovery test", prompt: "Write the files.", kind: .none,
        budget: GoalBudget(toolCalls: options["--budget"].flatMap(Int.init)))
}
if options.flags.contains("--recover") {
    let report = try await orchestrator.recover(processClock: SystemClock())
    let stopped = report.stopped.map(String.init).joined(separator: ",")
    let resuming = report.resuming.joined(separator: ",")
    say("RECOVERED stopped=\(stopped) resuming=\(resuming)")
}
if let answer = options["--approval"] {
    let pending = try store.read { db in
        try String.fetchOne(db, sql: "SELECT id FROM approvals WHERE state = 'pending'")
    }
    if let pending { try await orchestrator.answerApproval(pending, allow: answer == "allow") }
}
if let answer = options["--answer"] {
    let pending = try store.read { db in
        try String.fetchOne(db, sql: "SELECT id FROM questions WHERE state = 'pending'")
    }
    if let pending { try await orchestrator.answerQuestion(pending, answer: answer) }
}
if let budget = options["--raise-budget"].flatMap(Int.init) {
    try await orchestrator.setBudget("g1", GoalBudget(toolCalls: budget))
}
if let task = options["--pause"] { try await orchestrator.pause(goal: "g1", task: task) }
if let task = options["--unpause"] { try await orchestrator.unpause(goal: "g1", task: task) }
if options.flags.contains("--no-advance") {
    say("CHECKPOINT answered")
    await hang()
}

let progress = try await orchestrator.advance("g1")
let states = try store.tasks(goal: "g1").sorted { $0.id < $1.id }
    .map { "\($0.id)=\($0.state)\($0.blockedReason.map { "(\($0))" } ?? "")" }
say("TASKS \(states.joined(separator: " "))")
switch progress {
case .readyToMerge: say("PROGRESS ready")
case .onboarded: say("PROGRESS onboarded")
case .waiting: say("PROGRESS waiting")
case .budgetPaused: say("PROGRESS budget")
case .waitingForGoal(let id): say("PROGRESS after \(id)")
case .awaitingPlanApproval: say("PROGRESS approval")
case .problem(let problem): say("PROGRESS problem \(problem.title)")
case .failed(let ids): say("PROGRESS failed \(ids.joined(separator: ","))")
case .databasePaused(let banner): say("PROGRESS database \(banner.code)")
case .startsPaused(let reason): say("PROGRESS starts-paused \(reason)")
}
if checkpoint == "after" {
    say("CHECKPOINT after")
    await hang()
}

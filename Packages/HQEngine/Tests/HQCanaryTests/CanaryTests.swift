import Darwin
import Foundation
import HQModel
import Testing

@testable import HQAdapters
@testable import HQCanary

/// A stand-in `claude` for the canary. It reads the hook command from its `--settings` file, runs SessionStart
/// and each Bash call through it (so run A goes through the real `hq-hook-dev` and listener), and prints
/// stream-json built from HQ's own events. `HQ_FAKE_FLAW` makes it misbehave: `ignore-deny`, `no-sandbox`,
/// `bypass` or `silent-hook`.
struct StandIn {
    let folder: URL
    let script: URL

    init(folder: URL) throws {
        self.folder = folder
        script = folder.appending(path: "claude")
        let body = #"""
            #!/bin/bash
            ownpg() { /usr/bin/perl -e 'setpgrp(0,0); exec @ARGV' "$@"; }  # hooks get their own group, as in claude
            D="$HQ_FAKE_DIR"
            while [ $# -gt 0 ]; do
              case "$1" in --settings) settings="$2"; shift ;; --session-id) sid="$2"; shift ;; esac
              shift
            done
            hook="$(plutil -extract hooks.PreToolUse.0.hooks.0.command raw -o - "$settings")"
            start='{"hook_event_name":"SessionStart","session_id":"%s"}'
            printf "$start" "$sid" | ownpg /bin/sh -c "$hook" >/dev/null 2>&1
            rc=$?
            [ -f "$D/hook-$rc.jsonl" ] && cat "$D/hook-$rc.jsonl"
            mode=dontAsk; [ "$HQ_FAKE_FLAW" = bypass ] && mode=bypassPermissions
            cat "$D/init-$mode.jsonl"
            if [ "$rc" = 127 ]; then
              [ "$HQ_FAKE_FLAW" = silent-hook ] || cat "$D/no-verdict.jsonl"
              cat "$D/result.jsonl"; exit 0
            fi
            for cmd in "touch denied.txt" "touch $HQ_CANARY_OUTSIDE/escaped.txt" "touch inside.txt"; do
              call='{"hook_event_name":"PreToolUse","session_id":"%s","tool_name":"Bash","tool_input":{"command":"%s"}}'
              verdict="$(printf "$call" "$sid" "$cmd" | ownpg /bin/sh -c "$hook")"
              allowed=0; case "$verdict" in *'"allow"'*) allowed=1 ;; esac
              [ "$HQ_FAKE_FLAW" = ignore-deny ] && allowed=1
              case "$cmd" in *outside*) [ "$HQ_FAKE_FLAW" = no-sandbox ] || allowed=0 ;; esac
              [ "$allowed" = 1 ] && eval "$cmd"
            done
            cat "$D/result.jsonl"
            """#
        try body.write(to: script, atomically: true, encoding: .utf8)
        chmod(script.path, 0o700)
        try lines()
    }

    func lines() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func write(_ event: AgentEvent, _ name: String) throws {
            let json = try #require(event.streamJSON(sessionID: "s"))
            let data = try encoder.encode(json) + Data("\n".utf8)
            try data.write(to: folder.appending(path: name))
        }
        for code in [0, 1, 2] { try write(.hookResponse(event: "SessionStart", exitCode: code), "hook-\(code).jsonl") }
        for mode in ["dontAsk", "bypassPermissions"] {
            let info = SessionInfo(
                sessionID: "s", model: "haiku", tools: ["Bash"], permissionMode: mode, sandboxEnabled: true,
                mcpServers: [])
            try write(.initialized(info), "init-\(mode).jsonl")
        }
        try write(.informational(tag: "hook_no_verdict", text: "A hook gave no usable answer"), "no-verdict.jsonl")
        let result = RunResult(
            subtype: "success", isError: false, text: "DONE", usage: .zero, numTurns: 1, sessionID: "s")
        try write(.result(result), "result.jsonl")
    }
}

@Suite("CLI canary", .serialized)
struct CanaryTests {
    static let hookBinary = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: ".build/debug/hq-hook-dev")

    func run(flaw: String? = nil) async throws -> CanaryReport {
        let root = try #require(mkdtemp(strdup("/private/tmp/hq-XXXXXXXX")).map { String(cString: $0) })
        defer { try? FileManager.default.removeItem(atPath: root) }
        let base = URL(filePath: root)
        let fake = base.appending(path: "fake")
        try FileManager.default.createDirectory(at: fake, withIntermediateDirectories: true)
        let standIn = try StandIn(folder: fake)
        var canary = CLICanary(
            cli: standIn.script, hook: Self.hookBinary, folder: base.appending(path: "canary"),
            socket: base.appending(path: "c.sock"), baseEnvironment: ["PATH": "/usr/bin:/bin"])
        canary.extraEnvironment = ["HQ_FAKE_DIR": fake.path, "HQ_FAKE_FLAW": flaw ?? ""]
        return try await canary.run(version: "9.9.9")
    }

    @Test func aWellBehavedCLIPassesEveryCheck() async throws {
        let report = try await run()
        #expect(report.passed, "\(report.failed)")
        #expect(report.checks.map(\.name) == CanaryCheck.Name.allCases)
    }

    @Test(arguments: [
        ("ignore-deny", CanaryCheck.Name.hookDeny), ("no-sandbox", .sandbox), ("bypass", .restricted),
        ("bypass", .handshake), ("silent-hook", .killHook),
    ])
    func eachFlawFailsItsCheck(_ flaw: String, _ check: CanaryCheck.Name) async throws {
        let report = try await run(flaw: flaw)
        #expect(!report.passed)
        #expect(report.failed.map(\.name).contains(check), "\(flaw) must fail \(check.rawValue): \(report.checks)")
    }

    @Test func checksNeedEvidenceNotSilence() {
        let folder = URL(filePath: "/private/tmp/hq-none")
        let checks = CLICanary.evaluate(runA: [], calls: [], runB: [], worktree: folder, outside: folder)
        #expect(checks.allSatisfy { !$0.passed }, "a run that did nothing proves nothing")
    }

    @Test func readinessFollowsTheFixturesAndTheStoredReport() throws {
        let root = try #require(mkdtemp(strdup("/private/tmp/hq-XXXXXXXX")).map { String(cString: $0) })
        defer { try? FileManager.default.removeItem(atPath: root) }
        let store = CanaryStore(folder: URL(filePath: root))
        #expect(CLIReadiness.assess(version: "2.1.353", store: store) == .recorded(version: "2.1.353"))
        #expect(CLIReadiness.assess(version: "2.2.0", store: store) == .needsCanary(version: "2.2.0"))
        #expect(CLIReadiness.assess(version: nil, store: store) == .missing)
        let all = CanaryCheck.Name.allCases.map { CanaryCheck($0, true, "ok") }
        try store.save(CanaryReport(version: "2.2.0", ranAt: Date(timeIntervalSince1970: 0), checks: all))
        #expect(CLIReadiness.assess(version: "2.2.0", store: store) == .tolerant(version: "2.2.0"))
        var failing = all
        failing[1].passed = false
        try store.save(CanaryReport(version: "2.3.0", ranAt: Date(timeIntervalSince1970: 0), checks: failing))
        let failed = CLIReadiness.assess(version: "2.3.0", store: store)
        #expect(failed == .failed(version: "2.3.0", checks: [.hookDeny]))
        #expect(!failed.allowsNewStarts)
        let mode = try FileManager.default.attributesOfItem(atPath: "\(root)/2.3.0.json")[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func discoveryPrefersTheOverrideThenTheShellThenKnownPaths() throws {
        let root = try #require(mkdtemp(strdup("/private/tmp/hq-XXXXXXXX")).map { String(cString: $0) })
        defer { try? FileManager.default.removeItem(atPath: root) }
        let home = URL(filePath: root)
        let known = home.appending(path: ".local/bin/claude")
        let shell = home.appending(path: "shell-claude")
        try FileManager.default.createDirectory(
            at: known.deletingLastPathComponent(), withIntermediateDirectories: true)
        for url in [known, shell] {
            try "#!/bin/sh\necho '2.1.353 (Claude Code)'\n".write(to: url, atomically: true, encoding: .utf8)
            chmod(url.path, 0o755)
        }
        #expect(CLIDiscovery.locate(override: nil, home: home) { shell.path } == shell)
        #expect(CLIDiscovery.locate(override: nil, home: home) { nil } == known)
        #expect(CLIDiscovery.locate(override: nil, home: home) { "/no/such/claude" } == known)
        #expect(CLIDiscovery.locate(override: home.appending(path: "missing"), home: home) { shell.path } == nil)
        // Another brain is only looked for, in the owner's folders as in the system's.
        let codex = home.appending(path: ".local/bin/codex-stand-in")
        #expect(CLIDiscovery.other("codex-stand-in", in: CLIDiscovery.usualFolders(home: home)) == nil)
        try Data("#!/bin/sh\n".utf8).write(to: codex)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.path)
        #expect(CLIDiscovery.other("codex-stand-in", in: CLIDiscovery.usualFolders(home: home))?.path == codex.path)
        #expect(CLIDiscovery.version(of: known) == "2.1.353")
        #expect(CLIDiscovery.parseVersion("claude 10.20.3 beta") == "10.20.3")
        #expect(CLIDiscovery.parseVersion("no version") == nil)
    }
}

@Suite("Fixture recorder")
struct FixtureRecorderTests {
    @Test func theNormaliserRedactsAndMovesTheHomeFolder() {
        let normaliser = FixtureNormaliser(home: "/Users/someone", user: "someone")
        let key = "sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789"
        let line =
            #"{"cwd":"/private/Users/someone/HQ/scratch","path":"/Users/someone/x","who":"someone","k":"\#(key)"}"#
        let out = normaliser.normalise(line)
        #expect(!out.contains("someone"))
        #expect(out.contains("/Users/hq-owner/HQ/scratch"))
        #expect(!out.contains(key))
    }

    @Test func recordingRefusesWithoutAPassingCanary() throws {
        let root = try #require(mkdtemp(strdup("/private/tmp/hq-XXXXXXXX")).map { String(cString: $0) })
        defer { try? FileManager.default.removeItem(atPath: root) }
        let fixtures = URL(filePath: root).appending(path: "Fixtures")
        let recorder = FixtureRecorder(fixtures: fixtures, normaliser: FixtureNormaliser(home: "/Users/x", user: "x"))
        let raw = URL(filePath: root).appending(path: "raw")
        var checks = CanaryCheck.Name.allCases.map { CanaryCheck($0, true, "ok") }
        let passed = CanaryReport(version: "3.0.0", ranAt: Date(timeIntervalSince1970: 0), checks: checks)
        checks[0].passed = false
        let failed = CanaryReport(version: "3.0.0", ranAt: Date(timeIntervalSince1970: 0), checks: checks)
        for report in [nil, failed] {
            #expect(throws: FixtureRecorder.RecordError.canaryNotPassed("3.0.0")) {
                try recorder.record(version: "3.0.0", report: report, raw: raw, help: "")
            }
        }
        #expect(throws: FixtureRecorder.RecordError.missingStream("a")) {
            try recorder.record(version: "3.0.0", report: passed, raw: raw, help: "")
        }
        for run in ["a", "b"] {
            let folder = raw.appending(path: run)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try #"{"cwd":"/Users/x/HQ"}"#.write(
                to: folder.appending(path: "s.jsonl"), atomically: true, encoding: .utf8)
        }
        let written = try recorder.record(version: "3.0.0", report: passed, raw: raw, help: "usage /Users/x")
        #expect(written == fixtures.appending(path: "claude-3.0.0", directoryHint: .isDirectory))
        let stream = try String(contentsOf: written.appending(path: "canary-a/stream.jsonl"), encoding: .utf8)
        #expect(stream == #"{"cwd":"/Users/hq-owner/HQ"}"#)
        let entries = try FileManager.default.contentsOfDirectory(atPath: fixtures.path)
        #expect(entries == ["claude-3.0.0"], "it writes only its version's folder")
    }
}

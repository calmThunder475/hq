import Darwin
import Foundation
import HQHookKit
import HQModel
import Testing

@testable import HQAdapters
@testable import HQListener

/// A stand-in `claude`: it records its arguments and environment, runs the real `hq-hook-dev` for SessionStart
/// and one PreToolUse through the real listener, and prints stream-json lines built from HQ's own events.
struct FakeCLI {
    let folder: URL
    let script: URL
    static let hookBinary = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: ".build/debug/hq-hook-dev")

    init(folder: URL, initDelay: Double = 0) throws {
        self.folder = folder
        script = folder.appending(path: "claude")
        let body = """
            #!/bin/bash
            ownpg() { /usr/bin/perl -e 'setpgrp(0,0); exec @ARGV' "$@"; }  # hooks get their own group, as in claude
            printf '%s\\n' "$@" > "$HQ_FAKE_DIR/args"
            /usr/bin/env > "$HQ_FAKE_DIR/env"
            start='{"hook_event_name":"SessionStart","session_id":"%s"}'
            printf "$start" "$HQ_FAKE_SID" | ownpg "$HQ_FAKE_HOOK" >/dev/null
            cat "$HQ_FAKE_DIR/hook-$?.jsonl"
            sleep \(initDelay)
            cat "$HQ_FAKE_DIR/init.jsonl"
            call='{"hook_event_name":"PreToolUse","session_id":"%s","tool_name":"Bash",'
            call+='"tool_input":{"command":"git push"}}'
            printf "$call" "$HQ_FAKE_SID" | ownpg "$HQ_FAKE_HOOK" > "$HQ_FAKE_DIR/decision.json"
            cat "$HQ_FAKE_DIR/result.jsonl"
            """
        try body.write(to: script, atomically: true, encoding: .utf8)
        chmod(script.path, 0o700)
    }

    func writeLines(session: String, tools: [String]) throws {
        func line(_ event: AgentEvent) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let json = try #require(event.streamJSON(sessionID: session))
            return String(bytes: try encoder.encode(json), encoding: .utf8)! + "\n"
        }
        for code in [0, 1, 2] {
            try line(.hookResponse(event: "SessionStart", exitCode: code))
                .write(to: folder.appending(path: "hook-\(code).jsonl"), atomically: true, encoding: .utf8)
        }
        let info = SessionInfo(
            sessionID: session, model: "test", tools: tools, permissionMode: "dontAsk", sandboxEnabled: true,
            mcpServers: [])
        try line(.initialized(info)).write(to: folder.appending(path: "init.jsonl"), atomically: true, encoding: .utf8)
        let result = RunResult(
            subtype: "success", isError: false, text: "done", usage: .zero, numTurns: 1, sessionID: session)
        try line(.result(result)).write(
            to: folder.appending(path: "result.jsonl"), atomically: true, encoding: .utf8)
    }

    func read(_ name: String) -> String {
        (try? String(contentsOf: folder.appending(path: name), encoding: .utf8)) ?? ""
    }
}

@Suite("Claude Code adapter", .serialized)
struct ClaudeAdapterTests {
    let session = "0f7c3a52-5b0e-4b7e-9c35-2d4f6a8b9c10"
    let tools = ["Bash", "Edit", "Glob", "Grep", "Read", "Write"]

    func adapter(_ rig: Rig, cli: FakeCLI) -> ClaudeCodeAdapter {
        var adapter = ClaudeCodeAdapter(
            executable: cli.script, hook: FakeCLI.hookBinary,
            settingsFolder: rig.folder.appending(path: "settings"), logFolder: rig.folder.appending(path: "logs"),
            baseEnvironment: ClaudeCodeAdapter.baseEnvironment(
                from: ["HOME": "/Users/hq-owner", "PATH": "/usr/bin:/bin", "AWS_SECRET_ACCESS_KEY": "x"],
                path: nil),
            parser: StreamParser(redactor: Redactor()))
        adapter.registry = rig.listener
        return adapter
    }

    func request(_ rig: Rig, cli: FakeCLI) -> RunRequest {
        let scratch = rig.folder.appending(path: "scratch")
        let limits = RunLimits(
            tools: tools, readOnly: [URL(filePath: "/Users/hq-owner/.claude/skills/gstack")], writable: [scratch],
            model: "haiku", systemPrompt: "You are the Backend developer.",
            environment: [
                "HQ_FAKE_DIR": cli.folder.path, "HQ_FAKE_HOOK": FakeCLI.hookBinary.path, "HQ_FAKE_SID": session,
            ])
        return RunRequest(
            goal: "g1", task: "t1", role: "backend-developer", purpose: .work, prompt: "Build it.",
            workingDirectory: cli.folder, sessionID: session, limits: limits)
    }

    func collect(_ run: AgentRun) async -> [AgentEvent] {
        var events: [AgentEvent] = []
        for await event in run.events { events.append(event) }
        return events
    }

    @Test func aRunGoesThroughTheListenerAndTheSandboxedSettings() async throws {
        let rig = try Rig(answer: .deny(reason: "HQ-HOOK-002: git push is never allowed in HQ."))
        defer { rig.tearDown() }
        let cli = try FakeCLI(folder: rig.folder)
        try cli.writeLines(session: session, tools: tools)
        let run = adapter(rig, cli: cli).start(request(rig, cli: cli), gate: rig.gate)
        #expect(run.process != nil)
        let events = await collect(run)
        #expect(rig.listener.state.withLock { $0.runs.isEmpty }, "the token dies with the run")

        #expect(events.contains(.hookResponse(event: "SessionStart", exitCode: 0)))
        #expect(events.contains { if case .initialized = $0 { true } else { false } })
        #expect(events.last == .exited(status: 0))
        #expect(rig.gate.calls.withLock { $0 } == ["start g1/t1 \(session)", "decide Bash git push"])
        #expect(cli.read("decision.json").contains("\"permissionDecision\":\"deny\""))

        let arguments = cli.read("args").split(separator: "\n").map(String.init)
        for flag in ["-p", "--restricted", "--verbose", "--strict-mcp-config"] { #expect(arguments.contains(flag)) }
        #expect(arguments.contains("dontAsk"))
        #expect(arguments.contains("Bash,Edit,Glob,Grep,Read,Write"))
        #expect(
            arguments.contains("Edit(//Users/hq-owner/.claude/skills/gstack/**)"), "read-only roots can't be edited")
        #expect(!arguments.contains { $0.hasPrefix("Bash(") }, "Bash is never on the static allowlist")
        #expect(!arguments.contains { $0.contains("dangerously") || $0 == "bypassPermissions" })
        #expect(Array(arguments.suffix(3)) == ["--session-id", session, "Build it."])

        let environment = cli.read("env")
        let token = environment.split(separator: "\n").first { $0.hasPrefix("\(HookWire.tokenVariable)=") }
            .map { String($0.dropFirst(HookWire.tokenVariable.count + 1)) }
        #expect(token.map(HookListener.hash) == run.tokenHash, "only the token's hash is kept")
        #expect(!environment.contains("AWS_SECRET_ACCESS_KEY"), "HQ's own environment isn't passed on")

        let settings = rig.folder.appending(path: "settings/\(session).json")
        let mode = try FileManager.default.attributesOfItem(atPath: settings.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let json = try String(contentsOf: settings, encoding: .utf8)
        #expect(json.contains("\"enabled\":true"))
        #expect(json.contains("\"failIfUnavailable\":true"))
        #expect(json.contains("\"allowUnsandboxedCommands\":false"))
        #expect(json.contains("\"denyRead\":[\"/Users/hq-owner\"]"))
        #expect(json.contains(FakeCLI.hookBinary.path))
        #expect(!FileManager.default.fileExists(atPath: cli.folder.appending(path: ".claude").path))
    }

    @Test func aRunWhoseInitNeverComesIsStopped() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let cli = try FakeCLI(folder: rig.folder, initDelay: 30)
        try cli.writeLines(session: session, tools: tools)
        var adapter = adapter(rig, cli: cli)
        adapter.handshakeWatchdog = .milliseconds(500)
        let started = Date()
        let events = await collect(adapter.start(request(rig, cli: cli), gate: rig.gate))
        #expect(Date().timeIntervalSince(started) < 10)
        #expect(!events.contains { if case .initialized = $0 { true } else { false } })
        guard case .exited(let status) = events.last else {
            Issue.record("the run must end")
            return
        }
        #expect(status != 0)
    }

    @Test func aCLIThatCannotStartEndsTheRun() async throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let cli = try FakeCLI(folder: rig.folder)
        var adapter = ClaudeCodeAdapter(
            executable: rig.folder.appending(path: "no-such-claude"), hook: FakeCLI.hookBinary,
            settingsFolder: rig.folder.appending(path: "settings"), logFolder: rig.folder.appending(path: "logs"),
            baseEnvironment: [:], parser: StreamParser(redactor: Redactor()))
        adapter.registry = rig.listener
        let events = await collect(adapter.start(request(rig, cli: cli), gate: rig.gate))
        #expect(events.last == .exited(status: 127))
        #expect(rig.listener.state.withLock { $0.runs.isEmpty })
    }

    @Test func aResumeContinuesTheSameSession() throws {
        let rig = try Rig()
        defer { rig.tearDown() }
        let cli = try FakeCLI(folder: rig.folder)
        var resumed = request(rig, cli: cli)
        resumed.resume = Resume(sessionID: session, note: "The owner allowed it. Continue.")
        let arguments = adapter(rig, cli: cli).arguments(
            for: resumed, sessionID: session, settings: URL(filePath: "/tmp/s.json"))
        #expect(Array(arguments.suffix(3)) == ["--resume", session, "The owner allowed it. Continue."])
        #expect(!arguments.contains("--session-id"))
    }
}

@Suite("Model and effort per run")
struct ModelArgumentTests {
    func arguments(_ limits: RunLimits, resume: Resume? = nil) -> [String] {
        let folder = URL(filePath: "/tmp/hq")
        let adapter = ClaudeCodeAdapter(
            executable: folder, hook: folder, settingsFolder: folder, logFolder: folder, baseEnvironment: [:],
            parser: StreamParser(redactor: Redactor()))
        let request = RunRequest(
            goal: "g1", task: "t1", role: "ceo", purpose: .work, prompt: "Go", workingDirectory: folder,
            resume: resume, limits: limits)
        return adapter.arguments(for: request, sessionID: "s1", settings: folder)
    }

    @Test func eachRunNamesItsModelAndEffort() throws {
        var limits = RunLimits(tools: ["Read"], model: "sonnet")
        #expect(!arguments(limits).contains("--effort"))
        limits.effort = .medium
        let new = arguments(limits)
        let model = try #require(new.firstIndex(of: "--model"))
        #expect(Array(new[model...].prefix(4)) == ["--model", "sonnet", "--effort", "medium"])
        limits.model = "opus"
        limits.effort = .high
        let resumed = arguments(limits, resume: Resume(sessionID: "s0", note: "Go on"))
        #expect(resumed.contains("opus") && resumed.contains("high"), "a resumed session can move to another model")
        #expect(Array(resumed.suffix(3)) == ["--resume", "s0", "Go on"])
    }
}

import Foundation
import HQModel
import Testing

@testable import HQAdapters

/// M7: Codex and Gemini behind the same protocol. The lines are written from the CLIs' own published formats
/// (`exec_events.rs` and `output/types.ts`); neither CLI is installed or run here.
@Suite("Codex and Gemini")
struct OtherBrainsTests {
    // swiftlint:disable line_length
    static let codex = """
        {"type":"thread.started","thread_id":"0199a213-81c0"}
        {"type":"turn.started"}
        {"type":"item.completed","item":{"id":"i0","type":"reasoning","text":"Look first."}}
        {"type":"item.started","item":{"id":"i1","type":"command_execution","command":"ls","aggregated_output":"","exit_code":null,"status":"in_progress"}}
        {"type":"item.completed","item":{"id":"i1","type":"command_execution","command":"ls","aggregated_output":"a.txt","exit_code":0,"status":"completed"}}
        {"type":"item.completed","item":{"id":"i2","type":"file_change","changes":[{"path":"a.txt","kind":"update"},{"path":"b.txt","kind":"add"}],"status":"completed"}}
        {"type":"item.started","item":{"id":"i3","type":"command_execution","command":"curl x","aggregated_output":"","exit_code":null,"status":"in_progress"}}
        {"type":"item.completed","item":{"id":"i3","type":"command_execution","command":"curl x","aggregated_output":"no","exit_code":null,"status":"declined"}}
        {"type":"item.completed","item":{"id":"i4","type":"agent_message","text":"Done. sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123456789"}}
        {"type":"turn.completed","usage":{"input_tokens":1000,"cached_input_tokens":800,"cache_write_input_tokens":50,"output_tokens":20,"reasoning_output_tokens":5}}
        """
    static let gemini = """
        {"type":"init","timestamp":"t","session_id":"s1","model":"gemini-x"}
        {"type":"message","timestamp":"t","role":"user","content":"Hello"}
        {"type":"message","timestamp":"t","role":"assistant","content":"I'll read ","delta":true}
        {"type":"message","timestamp":"t","role":"assistant","content":"the file.","delta":true}
        {"type":"tool_use","timestamp":"t","tool_name":"read_file","tool_id":"r1","parameters":{"file_path":"/w/a.txt"}}
        {"type":"tool_result","timestamp":"t","tool_id":"r1","status":"success","output":"text"}
        {"type":"tool_use","timestamp":"t","tool_name":"write_file","tool_id":"w1","parameters":{"file_path":"/etc/x"}}
        {"type":"tool_result","timestamp":"t","tool_id":"w1","status":"error","error":{"type":"policy","message":"denied"}}
        {"type":"error","timestamp":"t","severity":"warning","message":"Loop detected"}
        {"type":"message","timestamp":"t","role":"assistant","content":"Finished.","delta":true}
        {"type":"result","timestamp":"t","status":"success","stats":{"total_tokens":130,"input_tokens":100,"output_tokens":30,"cached":40,"input":60,"duration_ms":5,"tool_calls":2,"models":{}}}
        """
    // swiftlint:enable line_length

    static func request(
        _ tools: [String], prompt: String = "Do it", worktree: URL = URL(filePath: "/w"), writable: Bool = true
    ) -> RunRequest {
        var limits = RunLimits(
            tools: tools, readOnly: [URL(filePath: "/opt/skills")], writable: [URL(filePath: "/scratch/g1")],
            model: "m1", systemPrompt: "You are \"Dev\".\nBe brief.")
        limits.worktreeWritable = writable
        return RunRequest(
            goal: "g1", task: "t1", role: "backend-developer", purpose: .work, prompt: prompt,
            workingDirectory: worktree,
            sessionID: "11111111-2222-3333-4444-555555555555", limits: limits)
    }

    // MARK: Formats

    @Test func codexsLinesBecomeTheOfficesEvents() {
        let parser = CodexParser(redactor: Redactor())
        let events = Self.codex.split(separator: "\n").flatMap { parser.parse(line: String($0)) }
        #expect(events.first?.session == "0199a213-81c0")
        #expect(events.contains(.toolStart(id: "i1", name: "Bash", summary: "ls")))
        #expect(events.contains(.toolResult(id: "i1", isError: false, summary: "a.txt")))
        #expect(events.contains(.toolStart(id: "i2", name: "Edit", summary: "a.txt, b.txt")))
        #expect(events.contains(.toolResult(id: "i3", isError: true, summary: "no")), "a refused command is an error")
        guard case .result(let result)? = events.last else { return #expect(Bool(false), "no result") }
        #expect(result.usage == TokenUsage(input: 150, output: 20, cacheWrite: 50, cacheRead: 800))
        #expect(!result.isError && result.sessionID == "0199a213-81c0")
        #expect(result.text?.hasPrefix("Done.") == true && result.text?.contains("sk-ant") == false)
        #expect(!events.contains { $0.isUnknown })
    }

    @Test func geminisPiecesAreOneMessageAndItsToolsHaveTheOfficesNames() {
        let parser = GeminiParser(redactor: Redactor())
        let events = Self.gemini.split(separator: "\n").flatMap { parser.parse(line: String($0)) }
        #expect(events.first?.session == "s1")
        #expect(events.contains(.text("I'll read the file.")) && !events.contains(.text("Hello")))
        #expect(events.contains(.toolStart(id: "r1", name: "Read", summary: "/w/a.txt")))
        #expect(events.contains(.toolResult(id: "w1", isError: true, summary: "denied")))
        guard case .result(let result)? = events.last else { return #expect(Bool(false), "no result") }
        #expect(result.text == "Finished." && !result.isError)
        #expect(result.usage == TokenUsage(input: 60, output: 30, cacheWrite: 0, cacheRead: 40))
        #expect(!events.contains { $0.isUnknown })
    }

    @Test func aKeySplitOverTwoPiecesIsStillRedacted() {
        let parser = GeminiParser(redactor: Redactor())
        func piece(_ text: String) -> [AgentEvent] {
            parser.parse(line: #"{"type":"message","role":"assistant","delta":true,"content":"\#(text)"}"#)
        }
        #expect(piece("Key: sk-ant-api03-abcdefghij").isEmpty && piece("klmnopqrstuvwxyz0123456789").isEmpty)
        let events = parser.parse(line: #"{"type":"result","status":"success"}"#)
        #expect(!"\(events)".contains("abcdefghij"))
    }

    @Test func failuresAndUnknownLinesAreSaid() {
        let codex = CodexParser(redactor: Redactor()), gemini = GeminiParser(redactor: Redactor())
        guard
            case .result(let one)? = codex.parse(line: #"{"type":"turn.failed","error":{"message":"No plan"}}"#).first,
            case .result(let two)? = gemini.parse(
                line: #"{"type":"result","status":"error","error":{"type":"auth","message":"Sign in"}}"#
            ).first
        else { return #expect(Bool(false), "no result") }
        #expect(one.isError && one.text == "No plan" && two.isError && two.text == "Sign in")
        for parser in [codex, gemini] as [any LineParser] {
            #expect(parser.parse(line: #"{"type":"brand.new"}"#) == [.unknown("brand.new")])
            #expect(parser.parse(line: "npm warn") == [.unknown("not-json")] && parser.parse(line: " ").isEmpty)
        }
    }

    /// Neither tool has an event for a used-up plan: it is in the words of an error (owner change 19).
    @Test func aUsedUpPlanIsALimitAndOtherErrorsArent() throws {
        func limits(_ parser: any LineParser, _ line: String) -> [RateLimit] {
            parser.parse(line: line).compactMap { if case .rateLimit(let limit) = $0 { limit } else { nil } }
        }
        let codex = CodexParser(redactor: Redactor()), gemini = GeminiParser(redactor: Redactor())
        let words = "You’ve hit your usage limit. Try again at Dec 28th, 2026 3:45 PM."
        let used = limits(codex, #"{"type":"turn.failed","error":{"message":"\#(words)"}}"#)
        #expect(used.map(\.isLimited) == [true])
        #expect(limits(codex, #"{"type":"turn.failed","error":{"message":"No network"}}"#).isEmpty)
        let quota = #"{"type":"result","status":"error","error":{"type":"TerminalQuotaError","message":"Daily"}}"#
        #expect(limits(gemini, quota).count == 1)
        #expect(limits(gemini, #"{"type":"result","status":"success","stats":{}}"#).isEmpty)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 20)))
        func reset(_ kind: String?) -> DateComponents? {
            PlanLimit.reset(in: kind, after: now, calendar: calendar).map {
                calendar.dateComponents([.day, .hour, .minute], from: $0)
            }
        }
        #expect(reset(used.first?.kind) == DateComponents(day: 28, hour: 15, minute: 45))
        #expect(reset("plan until 11:05 pm.") == DateComponents(day: 26, hour: 23, minute: 5))
        #expect(reset("plan") == nil && reset("plan until later") == nil && reset(nil) == nil)
    }

    // MARK: Fences

    private static let folders = CLIFolders(settings: URL(filePath: "/s"), logs: URL(filePath: "/l"))
    private let codexAdapter = CodexAdapter(
        executable: URL(filePath: "/codex"), folders: folders, baseEnvironment: [:], redactor: Redactor())

    @Test func codexGetsAFenceOfItsOwnAndNoNetwork() {
        let arguments = codexAdapter.arguments(for: Self.request(["Read", "Edit", "Bash"], prompt: "--help"))
        for setting in [
            #"approval_policy="never""#, #"default_permissions="hq""#, "permissions.hq.network.enabled=false",
            #"web_search="disabled""#, "features.hooks=false", #"developer_instructions="You are \"Dev\".\nBe brief.""#,
        ] { #expect(arguments.contains(setting), "\(setting)") }
        let files = arguments.first { $0.hasPrefix("permissions.hq.filesystem=") } ?? ""
        #expect(files.contains(#"":workspace_roots"={"."="write",".git"="read"}"#))
        #expect(files.contains(#""/opt/skills"="read""#) && files.contains(#""/scratch/g1"="write""#))
        #expect(arguments.suffix(2) == ["--", "--help"], "a prompt is never read as an option")
        let reader = codexAdapter.arguments(for: Self.request(["Read"])).joined(separator: " ")
        #expect(!reader.contains(#"="write""#), "a role that only reads changes nothing")
        let writer = codexAdapter.arguments(for: Self.request(["Read", "Write"], writable: false)).joined()
        #expect(writer.contains(#"{"."="read""#) && writer.contains(#""/scratch/g1"="write""#))
    }

    @Test func nothingEverSkipsPermissions() {
        let request = Self.request(["Read", "Edit", "Bash", "WebSearch"])
        let gemini = GeminiAdapter(
            executable: URL(filePath: "/gemini"), folders: Self.folders, baseEnvironment: [:], redactor: Redactor())
        let all =
            codexAdapter.arguments(for: request)
            + gemini.arguments(for: request, sessionID: "s", policy: URL(filePath: "/p.toml"))
        for word in ["danger", "bypass", "yolo", "full-auto", "approve-for-me", "--trust", "skip-trust", "auto_edit"] {
            #expect(!all.contains { $0.contains(word) }, "\(word)")
        }
    }

    @Test func geminiReadsAndWritesFilesAndNothingElse() {
        let policy = GeminiAdapter.policy(for: Self.request(["Read", "Glob", "Grep", "Edit", "Bash", "WebFetch"]))
        #expect(policy.hasPrefix("[[rule]]\ntoolName = \"*\"\ndecision = \"deny\"\npriority = 1\n"))
        #expect(!policy.contains("run_shell_command") && !policy.contains("web_fetch"), "refused by the first rule")
        #expect(policy.contains(#"argsPattern = "\\x00\"file_path\":\"/w/""#), "\(policy)")
        #expect(policy.contains("/scratch/g1/"))
        #expect(policy.contains("priority = 900"), "a path with .. is refused")
        #expect(!GeminiAdapter.policy(for: Self.request(["Read"])).contains("write_file"))
        let documents = GeminiAdapter.policy(for: Self.request(["Read", "Write"], writable: false))
        #expect(!documents.contains(#"\"/w/"#) && documents.contains("/scratch/g1/"))
    }

    // MARK: Runs

    /// A stand-in CLI: a script that keeps its arguments and prints `lines`.
    private static func standIn(_ lines: String, then: String = "", in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try lines.write(to: folder.appending(path: "lines"), atomically: true, encoding: .utf8)
        let cli = folder.appending(path: "cli")
        let script = """
            #!/bin/sh
            printf '%s\\n' "$@" > '\(folder.path)/arguments'
            env > '\(folder.path)/environment'
            cat '\(folder.path)/lines'
            \(then)
            """
        try script.write(to: cli, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
        return cli
    }

    private struct NoGate: ApprovalGate {
        func decide(_ request: DecisionRequest) async -> Decision { .deny(reason: "") }
    }

    private static func adapter(_ brain: Brain, cli: URL, folder: URL) -> any AgentAdapter {
        let folders = CLIFolders(settings: folder.appending(path: "s"), logs: folder.appending(path: "l"))
        let base = ["PATH": "/usr/bin:/bin"]
        return brain == .codex
            ? CodexAdapter(executable: cli, folders: folders, baseEnvironment: base, redactor: Redactor())
            : GeminiAdapter(executable: cli, folders: folders, baseEnvironment: base, redactor: Redactor())
    }

    @Test(arguments: [Brain.codex, .gemini]) func aRunGoesThroughTheProtocol(brain: Brain) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-brain-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cli = try Self.standIn(brain == .codex ? Self.codex : Self.gemini, in: folder)
        var request = Self.request(["Read", "Edit"], worktree: folder)
        request.resume = Resume(sessionID: "old-one", note: "Yes, go on.")
        let run = Self.adapter(brain, cli: cli, folder: folder).start(request, gate: NoGate())
        var events: [AgentEvent] = []
        for await event in run.events { events.append(event) }
        #expect(events.last == .exited(status: 0) && run.process != nil)
        #expect(events.contains { if case .result(let result) = $0 { !result.isError } else { false } })
        let arguments = try String(contentsOf: folder.appending(path: "arguments"), encoding: .utf8)
        #expect(arguments.contains("old-one") && arguments.contains("Yes, go on."), "it resumes its session")
        let environment = try String(contentsOf: folder.appending(path: "environment"), encoding: .utf8)
        #expect(!environment.contains("HOME="), "it gets only what HQ gives it")
        if brain == .gemini {
            let policy = folder.appending(path: "s/old-one.toml")
            let mode = try FileManager.default.attributesOfItem(atPath: policy.path)[.posixPermissions] as? Int
            #expect(mode == 0o600)
        }
        // The second lock: without Claude Code's proof the engine stops the run before it may act.
        var check = HandshakeVerifier(expectedTools: ["Read", "Edit"]).start()
        let outcomes = events.map { check.observe($0) }
        #expect(!outcomes.contains { if case .passed = $0 { true } else { false } })
        #expect(outcomes.contains { if case .failed = $0 { true } else { false } })
    }

    @Test(arguments: [Brain.codex, .gemini]) func stoppingEndsTheProcess(brain: Brain) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-brain-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = (brain == .codex ? Self.codex : Self.gemini).split(separator: "\n")[0] + "\n"
        let cli = try Self.standIn(String(first), then: "exec sleep 60", in: folder)
        let run = Self.adapter(brain, cli: cli, folder: folder).start(
            Self.request(["Read"], worktree: folder), gate: NoGate())
        for await event in run.events where event.session != nil { run.stop() }
        let process = try #require(run.process)
        #expect(!ProcessGroup.isAlive(process))
    }

    @Test func aMissingCLIIsSaid() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-brain-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let run = Self.adapter(.codex, cli: folder.appending(path: "none"), folder: folder)
            .start(Self.request(["Read"], worktree: URL(filePath: "/")), gate: NoGate())
        var events: [AgentEvent] = []
        for await event in run.events { events.append(event) }
        #expect(events.first?.isUnknown == true && events.last == .exited(status: 127))
    }
}

extension AgentEvent {
    fileprivate var session: String? { if case .initialized(let info) = self { info.sessionID } else { nil } }
    fileprivate var isUnknown: Bool { if case .unknown = self { true } else { false } }
}

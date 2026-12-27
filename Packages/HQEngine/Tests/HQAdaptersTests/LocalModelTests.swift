import Foundation
import HQModel
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters

/// Owner change 20's local model, on a stand-in runner. HQ carries out the tools, so the fence is HQ's own.
@Suite("Local models")
struct LocalModelTests {
    struct Gate: ApprovalGate {
        var answer: @Sendable (DecisionRequest) -> Decision = { _ in .allow }
        func decide(_ request: DecisionRequest) async -> Decision { answer(request) }
    }

    /// A folder to work in, one beside it, and a link from the first to the second.
    struct Place {
        let root = URL(filePath: "/private/tmp/hq-local-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        var work: URL { root.appending(path: "work", directoryHint: .isDirectory) }
        var other: URL { root.appending(path: "other", directoryHint: .isDirectory) }

        init() throws {
            for folder in [work, other] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            try "secret".write(to: other.appending(path: "private.txt"), atomically: true, encoding: .utf8)
            try "Hello there".write(to: work.appending(path: "a.txt"), atomically: true, encoding: .utf8)
            try FileManager.default.createSymbolicLink(at: work.appending(path: "way-out"), withDestinationURL: other)
            try FileManager.default.createSymbolicLink(
                at: work.appending(path: "nowhere"), withDestinationURL: other.appending(path: "new.txt"))
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    static let writer = ["Read", "Grep", "Glob", "Edit", "Write"]

    static func request(_ folder: URL, tools: [String] = writer, resume: Resume? = nil) -> RunRequest {
        var request = RunRequest(
            goal: "g1", task: "t1", role: "content-writer", purpose: .work, prompt: "Write it.",
            workingDirectory: folder, resume: resume, sessionID: "s1", limits: RunLimits(tools: tools))
        request.brain = .local
        return request
    }

    /// Plays the replies in order and returns what the run said.
    static func run(
        _ replies: [String], _ request: RunRequest, gate: Gate = Gate(),
        sent: @Sendable ([[String: JSONValue]]) -> Void = { _ in }
    ) async throws -> [AgentEvent] {
        let turn = Mutex(0)
        let runner = try StandInRunner { path, _ in
            guard path == "/api/chat" else { return nil }
            return turn.withLock { index in
                defer { index += 1 }
                return index < replies.count ? replies[index] : StandInRunner.says("Done.")
            }
        }
        defer { runner.stop() }
        let adapter = LocalAdapter(runner: LocalRunner(port: runner.port), model: "tools:7b", redactor: Redactor())
        var events: [AgentEvent] = []
        for await event in adapter.start(request, gate: gate).events { events.append(event) }
        sent(runner.bodies)
        return events
    }

    static func result(_ events: [AgentEvent]) -> RunResult? {
        events.compactMap { if case .result(let result) = $0 { result } else { nil } }.last
    }

    @Test func onlyModelsOnThisMacThatCanUseToolsCount() async throws {
        let runner = try StandInRunner { path, body in
            path == "/api/tags" ? StandInRunner.tags : path == "/api/show" ? StandInRunner.about(body) : nil
        }
        defer { runner.stop() }
        var local = LocalRunner(port: runner.port)
        guard case .ready(let models) = await local.look() else { Issue.record("not ready"); return }
        #expect(models.map(\.name) == ["tools:7b"], "the others are elsewhere, or can't use tools")
        #expect(models.first?.version == "tools-7b-dddddddddddd")
        #expect(!runner.asked.contains("/api/pull"), "HQ never downloads a model")
        // As if this Mac's address on the network answered too.
        local.otherAddresses = { ["127.0.0.1"] }
        #expect(await local.look() == .exposed)
        #expect(LocalRunner.networkAddresses().allSatisfy { !$0.hasPrefix("127.") })
    }

    @Test func nothingThereAndNoModelAreSaid() async throws {
        let runner = try StandInRunner { path, _ in path == "/api/tags" ? #"{"models":[]}"# : nil }
        #expect(await LocalRunner(port: runner.port).look() == .noModel)
        runner.stop()
        #expect(await LocalRunner(port: runner.port).look() == .notRunning)
    }

    /// A runner that sends HQ to another address is not followed.
    @Test func aRedirectIsNotFollowed() async throws {
        let other = try StandInRunner { _, _ in StandInRunner.tags }
        let runner = try StandInRunner { _, _ in "->http://127.0.0.1:\(other.port)/api/tags" }
        defer {
            other.stop()
            runner.stop()
        }
        #expect(await LocalRunner(port: runner.port).look() == .notRunning)
        #expect(other.asked.isEmpty)
    }

    @Test func itWorksInItsFolderWithTheToolsItHas() async throws {
        let place = try Place()
        defer { place.remove() }
        let sent = Mutex<[[String: JSONValue]]>([])
        let events = try await Self.run(
            [
                StandInRunner.wants("list_files", ["path": ""]),
                StandInRunner.wants("search", ["path": "", "text": "hello"]),
                StandInRunner.wants("write_file", ["path": "docs/new.md", "content": "One two"]),
                StandInRunner.wants("edit_file", ["path": "docs/new.md", "old_text": "two", "new_text": "three"]),
                StandInRunner.wants("read_file", ["path": "docs/new.md"]),
                StandInRunner.says("All done."),
            ], Self.request(place.work), sent: { bodies in sent.withLock { $0 = bodies } })
        #expect(Self.result(events)?.text == "All done." && Self.result(events)?.isError == false)
        #expect(Self.result(events)?.usage.total == 90)
        #expect(try String(contentsOf: place.work.appending(path: "docs/new.md"), encoding: .utf8) == "One three")
        let results = events.compactMap { if case .toolResult(_, _, let text) = $0 { text } else { nil } }
        #expect(results == ["a.txt", "a.txt:1: Hello there", "Written.", "Changed.", "One three"])
        #expect(events.last == .exited(status: 0))
        let bodies = sent.withLock { $0 }
        #expect(bodies.allSatisfy { $0["model"] == "tools:7b" && $0["stream"] == .bool(false) })
        #expect(bodies.first.map { "\($0)" }?.contains("command") == false, "no command tool is offered")
    }

    @Test(arguments: [
        ("read_file", "/private/etc/hosts"), ("read_file", "../other/private.txt"),
        ("read_file", "way-out/private.txt"),
        ("list_files", "way-out"), ("search", "/"), ("write_file", "../other/x.txt"), ("write_file", "way-out/x.txt"),
        ("write_file", "nowhere"), ("write_file", ".git/config"), ("write_file", "docs/../../other/x.txt"),
    ])
    func outsideItsFolderIsRefusedBeforeTheGate(_ tool: String, _ path: String) async throws {
        let place = try Place()
        defer { place.remove() }
        let asked = Mutex(0)
        let gate = Gate { _ in
            asked.withLock { $0 += 1 }
            return .allow
        }
        let events = try await Self.run(
            [StandInRunner.wants(tool, ["path": .string(path), "content": "x", "text": "secret"])],
            Self.request(place.work), gate: gate)
        #expect(asked.withLock { $0 } == 0)
        #expect(events.contains { if case .toolResult(_, true, _) = $0 { true } else { false } })
        #expect(!"\(events)".contains("secret"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.other.path) == ["private.txt"])
    }

    @Test func aReadingRunHasNoWayToWriteAndCommandsDontExist() async throws {
        let place = try Place()
        defer { place.remove() }
        let events = try await Self.run(
            [
                StandInRunner.wants("write_file", ["path": "x.txt", "content": "x"]),
                StandInRunner.wants("bash", ["path": "", "command": "ls"]),
            ], Self.request(place.work, tools: ["Read", "Grep", "Glob"]))
        #expect(!events.contains { if case .toolStart = $0 { true } else { false } })
        #expect(!FileManager.default.fileExists(atPath: place.work.appending(path: "x.txt").path))
    }

    /// HQ's gate decides here too, and a task that waits for the owner goes on in the same conversation.
    @Test func theGateDecidesAndAHeldRunGoesOnAfterTheAnswer() async throws {
        let place = try Place()
        defer { place.remove() }
        let write = StandInRunner.wants("write_file", ["path": "x.txt", "content": "x"])
        let refused = try await Self.run(
            [write], Self.request(place.work), gate: Gate { _ in .deny(reason: "Not that") })
        #expect(refused.contains(.permissionDenied(tool: "Write", reason: "Not that")))
        #expect(!FileManager.default.fileExists(atPath: place.work.appending(path: "x.txt").path))

        let sent = Mutex<[[String: JSONValue]]>([])
        let runner = try StandInRunner { _, body in
            sent.withLock { $0.append(body) }
            return sent.withLock { $0.count } == 1 ? write : StandInRunner.says("Done.")
        }
        defer { runner.stop() }
        let adapter = LocalAdapter(runner: LocalRunner(port: runner.port), model: "tools:7b", redactor: Redactor())
        for await _ in adapter.start(Self.request(place.work), gate: Gate { _ in .hold(approvalID: "a") }).events {}
        #expect(sent.withLock { $0.count } == 1, "it stops there")
        let again = Self.request(place.work, resume: Resume(sessionID: "s1", note: "The owner said yes."))
        for await _ in adapter.start(again, gate: Gate()).events {}
        let last = sent.withLock { $0.last.map { "\($0)" } } ?? ""
        #expect(last.contains("Write it.") && last.contains("The owner said yes."))
        let lost = Self.request(place.work, resume: Resume(sessionID: "s2", note: "Go on."))
        var events: [AgentEvent] = []
        for await event in adapter.start(lost, gate: Gate()).events { events.append(event) }
        #expect(Self.result(events)?.isError == true, "HQ then starts it again with its notes")
    }

    /// A model that turns out to run on a server ends the run.
    @Test func anAnswerFromElsewhereIsntTaken() async throws {
        let place = try Place()
        defer { place.remove() }
        let events = try await Self.run(
            [#"{"message":{"content":"Hi"},"remote_host":"https://example.com"}"#], Self.request(place.work))
        #expect(Self.result(events)?.isError == true)
    }
}

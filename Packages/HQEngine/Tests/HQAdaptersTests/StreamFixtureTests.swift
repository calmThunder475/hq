import Foundation
import HQModel
import Testing

@testable import HQAdapters

/// The recorded claude 2.1.353 streams.
enum Fixtures {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/claude-2.1.353")

    static var streams: [URL] {
        get throws {
            try FileManager.default.subpathsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".jsonl") }.sorted()
                .map { root.appending(path: $0) }
        }
    }

    static func lines(_ relative: String) throws -> [String] {
        try String(contentsOf: root.appending(path: relative), encoding: .utf8).split(separator: "\n").map(String.init)
    }

    static func events(_ relative: String) throws -> [AgentEvent] {
        let parser = StreamParser(redactor: Redactor())
        return try lines(relative).flatMap(parser.parse(line:))
    }

    /// Every `type` or `type/subtype` that appears in any fixture stream.
    static var recordedTypes: Set<String> {
        get throws {
            var types: Set<String> = []
            for url in try streams {
                for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
                    guard let data = line.data(using: .utf8),
                        case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data)
                    else { continue }
                    types.insert(StreamParser.typeKey(object))
                }
            }
            return types
        }
    }

    static func finalText(_ relative: String) throws -> String {
        for event in try events(relative).reversed() {
            if case .result(let result) = event, let text = result.text { return text }
        }
        return ""
    }
}

@Suite("Stream parser on the recorded fixtures")
struct StreamFixtureTests {
    @Test func everyRecordedTypeIsKnown() throws {
        #expect(try Fixtures.recordedTypes == AgentEvent.knownTypes)
        for url in try Fixtures.streams {
            let relative = String(url.path.dropFirst(Fixtures.root.path.count + 1))
            let unknown = try Fixtures.events(relative).filter { if case .unknown = $0 { true } else { false } }
            #expect(unknown.isEmpty, "\(relative): \(unknown)")
        }
    }

    @Test func runOneParsesInitToolsAndUsage() throws {
        let events = try Fixtures.events("run1-sandbox/stream.jsonl")
        let info = events.compactMap { if case .initialized(let info) = $0 { info } else { nil } }.first
        #expect(info?.tools == ["Bash"])
        #expect(info?.sandboxEnabled == true)
        #expect(info?.permissionMode == "dontAsk")
        let result = try #require(events.compactMap { if case .result(let result) = $0 { result } else { nil } }.first)
        #expect(result.subtype == "success")
        #expect(result.usage == TokenUsage(input: 8, output: 617, cacheWrite: 6482, cacheRead: 29437))
        #expect(
            events.contains {
                if case .toolStart(_, "Bash", let summary) = $0 { summary.hasPrefix("echo inside") } else { false }
            })
        #expect(events.last.map { if case .result = $0 { true } else { false } } == true)
    }

    @Test func deadHookRunsCarryTheNoVerdictTag() throws {
        let events = try Fixtures.events("run2-deadhook/stream.jsonl")
        #expect(
            events.contains(
                .informational(
                    tag: "hook_no_verdict", text: "A hook gave no usable answer, so it didn't check this action.")))
        #expect(events.contains { if case .permissionDenied("Read", _) = $0 { true } else { false } })
    }

    @Test func handshakePassesOnlyWithTheSessionStartHookFirst() throws {
        func outcome(_ relative: String, tools: Set<String>) throws -> HandshakeVerifier.Outcome {
            var check = HandshakeVerifier(expectedTools: tools).start()
            for event in try Fixtures.events(relative) {
                let result = check.observe(event)
                if result != .pending { return result }
            }
            return .pending
        }
        guard case .passed = try outcome("run1-sandbox/stream.jsonl", tools: ["Bash"]) else {
            Issue.record("run 1 should pass"); return
        }
        guard case .failed(let problems) = try outcome("run2-deadhook/stream.jsonl", tools: ["Read"]) else {
            Issue.record("run 2 has no SessionStart hook"); return
        }
        #expect(problems.contains("no SessionStart hook answered with exit 0 before system/init"))
        guard case .failed(let toolProblems) = try outcome("run1-sandbox/stream.jsonl", tools: ["Bash", "Read"]) else {
            Issue.record("wrong tools must fail"); return
        }
        #expect(toolProblems.count == 1)
    }

    @Test func questionsAreReadFromBlocksAndProse() throws {
        guard
            case .question(let question) = QuestionDetector.detect(
                try Fixtures.finalText("run10-question-path/q-stream-1.jsonl"))
        else {
            Issue.record("run 10 ends with an hq-question block"); return
        }
        #expect(question.recommended == "A")
        #expect(question.options.map(\.label) == ["A", "B", "C"])
        let prose = try Fixtures.finalText("run9-gstack-prose-question/stream.jsonl")
        #expect(QuestionDetector.detect(prose) == .prose(prose))
        let broken = "Here.\n\n```hq-question\n{\"question\": \n```"
        guard case .invalid(_, let note) = QuestionDetector.detect(broken) else {
            Issue.record("invalid block"); return
        }
        #expect(note.contains("isn't valid JSON"))
        #expect(QuestionDetector.detect("Done. I wrote the file and the tests pass.") == nil)
    }

    @Test func verdictsAndRedaction() {
        let text = "Looked.\n\n```hq-verdict\n{\"verdict\": \"fail\", \"notes\": \"missing test\"}\n```"
        #expect(HQVerdict.find(in: text) == HQVerdict(verdict: .fail, notes: "missing test"))
        #expect(HQVerdict.find(in: "no block") == nil)
        let parser = StreamParser(redactor: Redactor())
        let secret = "sk-ant-api03-" + String(repeating: "b", count: 40)
        let line =
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t","name":"Bash","#
            + #""input":{"command":"curl -H 'x-api-key: \#(secret)'"}}]}}"#
        let events = parser.parse(line: line)
        guard case .toolStart(_, _, let summary)? = events.first else { Issue.record("tool start"); return }
        #expect(!summary.contains(secret))
    }
}

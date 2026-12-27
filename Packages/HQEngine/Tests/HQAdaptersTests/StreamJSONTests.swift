import Foundation
import HQModel
import Testing

@testable import HQAdapters

@Suite("streamJSON is the parser's inverse")
struct StreamJSONTests {
    let parser = StreamParser(redactor: Redactor())

    func roundTrips(_ event: AgentEvent) -> Bool {
        guard let line = event.streamJSON(), case .object(let object) = line else { return event.isExit }
        return parser.parse(object) == [event]
    }

    @Test func everyRecordedEventParsesBackToItself() throws {
        var count = 0
        for url in try Fixtures.streams {
            for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
                for event in parser.parse(line: String(line)) where event != .unknown("not-json") {
                    #expect(roundTrips(event), "\(url.lastPathComponent): \(event)")
                    count += 1
                }
            }
        }
        #expect(count > 100)
    }

    @Test func everyScenarioEventParsesBackToItself() throws {
        for name in Scenario.bundledNames {
            for run in try Scenario.bundled(name).runs {
                for case .object(let object)? in run.steps.map(\.event) {
                    for event in parser.parse(object) { #expect(roundTrips(event), "\(name): \(event)") }
                }
            }
        }
    }

    @Test func eventsAreCodable() throws {
        let events: [AgentEvent] = [
            .toolStart(id: "t1", name: "Bash", summary: "swift test"), .exited(status: 1), .unknown("mystery"),
            .rateLimit(RateLimit(status: "rejected", resetsAt: Date(timeIntervalSince1970: 1_800_018_000), kind: nil)),
        ]
        let data = try JSONEncoder().encode(events)
        #expect(try JSONDecoder().decode([AgentEvent].self, from: data) == events)
        #expect(roundTrips(.unknown("mystery")))
    }

    @Test func occurrencePicksTheNthMatchingRequest() throws {
        let step = Scenario.Step(atMs: 0, event: nil, decide: nil, write: nil, commit: nil, exit: 0)
        let scenario = Scenario(
            name: "n", summary: "", derivedFrom: [],
            runs: [
                .init(match: .init(task: "t1", occurrence: 1), steps: [step]),
                .init(match: .init(task: "t1", occurrence: 2), steps: [step, step]),
            ])
        let request = RunRequest(
            goal: "g", task: "t1", role: "r", purpose: .work, attempt: 1, prompt: "",
            workingDirectory: URL(filePath: "/"),
            resume: nil)
        var seen: [Int: Int] = [:]
        #expect(scenario.script(for: request, seen: &seen)?.steps.count == 1)
        #expect(scenario.script(for: request, seen: &seen)?.steps.count == 2)
        #expect(scenario.script(for: request, seen: &seen) == nil)
    }
}

extension AgentEvent {
    var isExit: Bool { if case .exited = self { true } else { false } }
}

@Suite("Usage windows")
struct UsageWindowTests {
    @Test func theFullestUsageWindowIsRead() {
        let line =
            #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","unifiedWindows":"#
            + #"{"five_hour":{"utilization":0.27},"seven_day":{"utilization":0.83}}}}"#
        guard case .rateLimit(let limit)? = StreamParser(redactor: Redactor()).parse(line: line).first else {
            Issue.record("a rate limit event")
            return
        }
        #expect(limit.utilization == 0.83)
        #expect(!limit.isLimited)
    }
}

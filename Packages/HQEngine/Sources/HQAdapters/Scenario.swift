import Foundation
import HQModel

/// A FakeAdapter scenario: scripted runs, each picked by what the orchestrator asks for. Event steps keep the
/// shapes recorded in the spike fixtures (`derived_from`); a test checks every event type exists there.
public struct Scenario: Sendable, Equatable, Codable {
    public var name: String
    public var summary: String
    /// Fixture files (under `Tests/Fixtures/claude-2.1.353/`) the event shapes were taken from.
    public var derivedFrom: [String]
    /// The first run whose `match` fits the request is played.
    public var runs: [Script]

    public init(name: String, summary: String, derivedFrom: [String], runs: [Script]) {
        self.name = name
        self.summary = summary
        self.derivedFrom = derivedFrom
        self.runs = runs
    }

    enum CodingKeys: String, CodingKey {
        case name, summary, runs
        case derivedFrom = "derived_from"
    }

    public struct Script: Sendable, Equatable, Codable {
        public var match: Match
        public var steps: [Step]

        public init(match: Match, steps: [Step]) {
            self.match = match
            self.steps = steps
        }
    }

    /// Every field is optional; a missing field matches anything.
    public struct Match: Sendable, Equatable, Codable {
        public var purpose: RunPurpose?
        public var task: String?
        public var role: String?
        public var attempt: Int?
        public var resume: Bool?
        /// Only the n-th request (from 1) that fits the other fields: replays repeat the same request shape.
        public var occurrence: Int?

        public init(
            purpose: RunPurpose? = nil, task: String? = nil, role: String? = nil, attempt: Int? = nil,
            resume: Bool? = nil, occurrence: Int? = nil
        ) {
            self.purpose = purpose
            self.task = task
            self.role = role
            self.attempt = attempt
            self.resume = resume
            self.occurrence = occurrence
        }

        public func fits(_ request: RunRequest) -> Bool {
            (purpose == nil || purpose == request.purpose) && (task == nil || task == request.task)
                && (role == nil || role == request.role) && (attempt == nil || attempt == request.attempt)
                && (resume == nil || resume == (request.resume != nil))
        }
    }

    /// One step, at `at_ms` after the run started. Exactly one action field is set.
    public struct Step: Sendable, Equatable, Codable {
        public var atMs: Int
        /// A stream-json event, as `claude -p --output-format stream-json` writes it.
        public var event: JSONValue?
        /// A tool call that goes through the approval gate.
        public var decide: Decide?
        /// A file the agent writes in its working directory.
        public var write: Write?
        /// `git add -A && git commit -m <message>` in the working directory.
        public var commit: String?
        /// The process exits with this status (no `result` before it means a crash).
        public var exit: Int32?

        public init(
            atMs: Int, event: JSONValue? = nil, decide: Decide? = nil, write: Write? = nil, commit: String? = nil,
            exit: Int32? = nil
        ) {
            self.atMs = atMs
            self.event = event
            self.decide = decide
            self.write = write
            self.commit = commit
            self.exit = exit
        }

        enum CodingKeys: String, CodingKey {
            case event, decide, write, commit, exit
            case atMs = "at_ms"
        }
    }

    public struct Decide: Sendable, Equatable, Codable {
        public var tool: String
        public var input: JSONValue

        public init(tool: String, input: JSONValue) {
            self.tool = tool
            self.input = input
        }
    }

    public struct Write: Sendable, Equatable, Codable {
        public var path: String
        public var text: String

        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    public func script(for request: RunRequest) -> Script? {
        runs.first { $0.match.fits(request) && $0.match.occurrence == nil }
    }

    /// The script for a request, counting occurrences: `seen[i]` is how many requests fitted run `i` before.
    public func script(for request: RunRequest, seen: inout [Int: Int]) -> Script? {
        var chosen: Script?
        for (index, run) in runs.enumerated() where run.match.fits(request) {
            seen[index, default: 0] += 1
            if chosen == nil, run.match.occurrence.map({ $0 == seen[index] }) ?? true { chosen = run }
        }
        return chosen
    }

    public static func load(_ url: URL) throws -> Scenario {
        try JSONDecoder().decode(Scenario.self, from: Data(contentsOf: url))
    }

    /// The scenarios bundled with HQAdapters (`happy`, `qa-fail-then-pass`, `needs-approval`, `question`,
    /// `rate-limit`, `crash`, and `demo`, the first-launch demo goal).
    public static func bundled(_ name: String) throws -> Scenario {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Scenarios") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Scenarios/\(name).json"])
        }
        return try load(url)
    }

    public static let bundledNames = [
        "happy", "qa-fail-then-pass", "needs-approval", "question", "rate-limit", "crash", "demo",
    ]
}

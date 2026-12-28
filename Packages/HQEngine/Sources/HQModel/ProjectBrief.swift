import Foundation

/// What HQ understood of one of the owner's projects (owner change 23). It lives in HQ's own data, never in the folder.
public struct ProjectBrief: Sendable, Equatable, Codable {
    public struct Command: Sendable, Equatable, Codable, Identifiable {
        /// "Build", "Run" or "Test".
        public var name: String
        public var command: String
        public var id: String { name + command }

        public init(name: String, command: String) { (self.name, self.command) = (name, command) }
    }

    public var what: String
    public var stack: [String]
    public var commands: [Command]
    /// "The login screen": where the owner stopped.
    public var lastWork: String?
    public var finished: [String]
    public var halfDone: [String]
    public var problems: [String]
    public var next: [String]
    public var failingTests: [String]
    /// The files that were read for it.
    public var files: [String]
    public var madeAt: Date?

    public init(
        what: String, stack: [String] = [], commands: [Command] = [], lastWork: String? = nil, finished: [String] = [],
        halfDone: [String] = [], problems: [String] = [], next: [String] = [], failingTests: [String] = [],
        files: [String] = [], madeAt: Date? = nil
    ) {
        (self.what, self.stack, self.commands, self.lastWork) = (what, stack, commands, lastWork)
        (self.finished, self.halfDone, self.problems, self.next) = (finished, halfDone, problems, next)
        (self.failingTests, self.files, self.madeAt) = (failingTests, files, madeAt)
    }

    enum CodingKeys: String, CodingKey {
        case what, stack, commands, finished, problems, next, files
        case lastWork = "last_work"
        case halfDone = "half_done"
        case failingTests = "failing_tests"
        case madeAt = "made_at"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func list(_ key: CodingKeys) throws -> [String] { try values.decodeIfPresent([String].self, forKey: key) ?? [] }
        self.init(
            what: try values.decode(String.self, forKey: .what), stack: try list(.stack),
            commands: try values.decodeIfPresent([Command].self, forKey: .commands) ?? [],
            lastWork: try values.decodeIfPresent(String.self, forKey: .lastWork), finished: try list(.finished),
            halfDone: try list(.halfDone), problems: try list(.problems), next: try list(.next),
            failingTests: try list(.failingTests), files: try list(.files),
            madeAt: try values.decodeIfPresent(Date.self, forKey: .madeAt))
    }

    /// Ready to keep: every line through `redact`, and no left-out file among the files.
    public func cleaned(_ leftOut: LeftOut, redact: (String) -> String) -> ProjectBrief {
        func lines(_ list: [String]) -> [String] {
            list.map { redact($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        var brief = self
        brief.what = redact(what).trimmingCharacters(in: .whitespacesAndNewlines)
        brief.commands = commands.filter { !$0.command.isEmpty }.map {
            .init(name: $0.name, command: redact($0.command))
        }
        brief.lastWork = lastWork.map(redact).flatMap { $0.isEmpty ? nil : $0 }
        (brief.stack, brief.finished, brief.halfDone) = (lines(stack), lines(finished), lines(halfDone))
        (brief.problems, brief.next, brief.failingTests) = (lines(problems), lines(next), lines(failingTests))
        brief.files = Array(Set(files)).filter { leftOut.why($0) == nil }.map(redact).sorted()
        return brief
    }

    /// For a CEO planning a goal in this project.
    public var words: String {
        var parts = ["What it is: \(what)"]
        func add(_ title: String, _ list: [String]) {
            if !list.isEmpty { parts.append("\(title):\n" + list.map { "- \($0)" }.joined(separator: "\n")) }
        }
        add("Tech stack", stack)
        add("Commands", commands.map { "\($0.name): \($0.command)" })
        if let lastWork { parts.append("The last work was on: \(lastWork)") }
        add("Failing tests", failingTests)
        add("Half done", halfDone)
        add("Known problems", problems)
        add("Suggested next steps", next)
        add("Finished", finished)
        return parts.joined(separator: "\n")
    }
}

/// What looking at a project once may use, guessed from its size. In tokens as the Usage page counts them, the cache's
/// included.
public enum OnboardingEstimate {
    public static func tokens(bytes: Int64, isCode: Bool) -> Int {
        let reading = Int(min(bytes / 4, 200_000))
        let guess = (isCode ? 250_000 : 120_000) + 4 * reading
        return (guess + 25_000) / 50_000 * 50_000
    }

    /// Where HQ stops and asks.
    public static func budget(_ estimate: Int) -> Int { estimate * 2 }
}

/// Whether a goal asks to go on where the owner stopped.
public enum ContinueWords {
    static let phrases = [
        "continue", "carry on", "go on with", "left off", "pick up", "next step", "keep going", "finish what",
    ]

    public static func isContinue(_ text: String) -> Bool {
        let text = text.lowercased()
        return phrases.contains(where: text.contains)
    }
}

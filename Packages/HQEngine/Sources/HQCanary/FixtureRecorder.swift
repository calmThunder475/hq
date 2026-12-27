import Foundation
import HQModel

/// Makes recorded streams safe to commit (plan, M3 "Fixture redaction"): every line goes through the `Redactor`,
/// and the owner's home folder, user name and the canary's scratch folder become the fixed `/Users/hq-owner`
/// layout the existing fixtures use, so path-based tests keep working.
public struct FixtureNormaliser: Sendable {
    public static let ownerHome = "/Users/hq-owner"
    public let home: String
    public let user: String
    public let redactor: Redactor

    public init(home: String, user: String, redactor: Redactor = Redactor()) {
        self.home = home.hasSuffix("/") ? String(home.dropLast()) : home
        self.user = user
        self.redactor = redactor
    }

    public func normalise(_ text: String) -> String {
        var text = redactor.redact(text)
        // Temporary folders resolve under /private; both spellings of the home become the fixture's.
        text = text.replacingOccurrences(of: "/private" + home, with: Self.ownerHome)
        text = text.replacingOccurrences(of: home, with: Self.ownerHome)
        if user.count >= 3 { text = text.replacingOccurrences(of: user, with: "hq-owner") }
        return text
    }
}

/// Writes a passing canary's raw streams as `claude-<version>/canary-a/stream.jsonl` and `canary-b/...`, plus
/// `help.txt`. It refuses unless the stored canary passed for that version, and writes only under the fixtures
/// folder it is given.
public struct FixtureRecorder: Sendable {
    public let fixtures: URL
    public let normaliser: FixtureNormaliser

    public init(fixtures: URL, normaliser: FixtureNormaliser) {
        self.fixtures = fixtures
        self.normaliser = normaliser
    }

    public enum RecordError: Error, Equatable, CustomStringConvertible {
        case canaryNotPassed(String)
        case missingStream(String)

        public var description: String {
            switch self {
            case .canaryNotPassed(let version):
                "HQ-CANARY-002: the canary hasn't passed for claude \(version). Run hq-canary run --confirm first."
            case .missingStream(let run): "HQ-CANARY-003: run \(run) left no stream to record."
            }
        }
    }

    @discardableResult
    public func record(version: String, report: CanaryReport?, raw: URL, help: String) throws -> URL {
        guard let report, report.version == version, report.passed else { throw RecordError.canaryNotPassed(version) }
        let folder = fixtures.appending(path: "claude-\(version)", directoryHint: .isDirectory)
        for run in ["a", "b"] {
            let source = raw.appending(path: run, directoryHint: .isDirectory)
            let files = (try? FileManager.default.contentsOfDirectory(atPath: source.path))?.filter {
                $0.hasSuffix(".jsonl")
            }
            guard let name = files?.sorted().first else { throw RecordError.missingStream(run) }
            let text = try String(contentsOf: source.appending(path: name), encoding: .utf8)
            let target = folder.appending(path: "canary-\(run)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try normaliser.normalise(text).write(
                to: target.appending(path: "stream.jsonl"), atomically: true, encoding: .utf8)
        }
        try normaliser.normalise(help).write(to: folder.appending(path: "help.txt"), atomically: true, encoding: .utf8)
        return folder
    }
}

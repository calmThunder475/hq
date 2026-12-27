import Foundation
import HQModel

/// A failed `git` command, as its card shows it: the code, the command, the exit code and the redacted message.
public struct GitFailure: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Kind: String, Sendable {
        case failed = "HQ-GIT-001"
        case lockedIndex = "HQ-GIT-002"
        case badRef = "HQ-GIT-003"
        case diskFull = "HQ-GIT-004"
    }

    public var kind: Kind
    public var arguments: [String]
    public var exitCode: Int32
    /// git's stderr after redaction.
    public var message: String

    public var code: String { kind.rawValue }
    public var command: String { "git " + arguments.joined(separator: " ") }
    public var description: String { "\(code): \(command) exited \(exitCode): \(message)" }

    static func kind(for stderr: String) -> Kind {
        if stderr.contains("index.lock") { return .lockedIndex }
        if stderr.contains("No space left on device") { return .diskFull }
        let badRef = [
            "unknown revision", "not a valid object name", "invalid reference", "bad revision", "did not match any",
        ]
        if badRef.contains(where: stderr.contains) { return .badRef }
        return .failed
    }
}

public struct GitResult: Sendable, Equatable {
    public var status: Int32
    public var stdout: String
    public var stderr: String

    /// stdout without its trailing newline.
    public var output: String { stdout.trimmingCharacters(in: .newlines) }
    public var lines: [String] { stdout.split(separator: "\n").map(String.init) }
}

/// Runs the `git` CLI. Commands in HQ's own repos run with hooks disabled; commands in the owner's repo don't
/// override the owner's config, and never take optional locks (so `git status` can't rewrite the owner's index).
public struct Git: Sendable {
    public var executable: URL
    public let redactor: Redactor
    public let emptyHooks: URL

    public init(executable: URL = URL(filePath: "/usr/bin/git"), redactor: Redactor, emptyHooks: URL) {
        self.executable = executable
        self.redactor = redactor
        self.emptyHooks = emptyHooks
    }

    /// The config every HQ-owned repo gets: no hooks, no signing prompts, and a neutral identity.
    var hqConfig: [String] {
        [
            "core.hooksPath=\(emptyHooks.path)", "commit.gpgsign=false", "tag.gpgsign=false", "user.name=HQ",
            "user.email=hq@localhost.invalid",
        ]
    }

    /// Runs `git` in an HQ-owned repo. Throws `GitFailure` on a non-zero exit unless `allowFailure`.
    @discardableResult
    public func run(_ arguments: [String], in directory: URL? = nil, allowFailure: Bool = false) throws -> GitResult {
        try execute(
            ["-c", "core.hooksPath=\(emptyHooks.path)"] + arguments, shown: arguments, in: directory,
            allowFailure: allowFailure)
    }

    /// Runs `git` in the owner's repo, with the owner's own config.
    @discardableResult
    public func runInOwnerRepo(_ arguments: [String], in directory: URL, allowFailure: Bool = false) throws -> GitResult
    {
        try execute(Self.ownerOverrides + arguments, shown: arguments, in: directory, allowFailure: allowFailure)
    }

    /// One-command overrides for the owner's repo, so HQ's reads never start an automatic gc, maintenance or an
    /// fsmonitor daemon that would write in the owner's `.git`. The owner's config files are not changed.
    static let ownerOverrides = ["-c", "gc.auto=0", "-c", "maintenance.auto=false", "-c", "core.fsmonitor=false"]

    private func execute(_ arguments: [String], shown: [String], in directory: URL?, allowFailure: Bool) throws
        -> GitResult
    {
        let finished = try Subprocess.run(
            executable, arguments: arguments, environment: Self.environment(), directory: directory)
        let result = GitResult(
            status: finished.status, stdout: Self.text(finished.stdout),
            stderr: redactor.redact(Self.text(finished.stderr)))
        if result.status != 0, !allowFailure {
            throw GitFailure(
                kind: GitFailure.kind(for: result.stderr), arguments: shown.map(redactor.redact),
                exitCode: result.status, message: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return result
    }

    /// git output as text: UTF-8, or Latin-1 (which accepts every byte) when a path isn't valid UTF-8.
    static func text(_ data: Data) -> String {
        String(bytes: data, encoding: .utf8) ?? String(bytes: data, encoding: .isoLatin1) ?? ""
    }

    static func environment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for key in [
            "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            "GIT_COMMON_DIR",
        ] {
            environment[key] = nil
        }
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["GIT_EDITOR"] = "true"
        environment["LC_ALL"] = "C"
        return environment
    }
}

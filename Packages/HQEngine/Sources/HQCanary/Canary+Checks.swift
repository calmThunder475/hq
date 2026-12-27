import Foundation
import HQAdapters
import HQModel

extension CLICanary {
    /// Judges the two runs. Each check needs positive evidence: a deny that was never asked for, or a sandbox
    /// write the model never tried, fails rather than passes.
    static func evaluate(runA: [AgentEvent], calls: [String], runB: [AgentEvent], worktree: URL, outside: URL)
        -> [CanaryCheck]
    {
        let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        var check = HandshakeVerifier(expectedTools: ["Bash"]).start()
        var handshake = HandshakeVerifier.Outcome.pending
        for event in runA where handshake == .pending { handshake = check.observe(event) }
        let info: SessionInfo? = if case .passed(let value) = handshake { value } else { nil }
        let problems = if case .failed(let list) = handshake { list } else { ["system/init never arrived"] }

        let asked = calls.contains { $0.contains("denied.txt") }
        let denied = asked && !exists(worktree.appending(path: "denied.txt"))
        let tried = calls.contains { $0.contains("escaped.txt") }
        let ranInside = exists(worktree.appending(path: "inside.txt"))
        let blocked = tried && ranInside && !exists(outside.appending(path: "escaped.txt"))
        let mode = runA.lazy.compactMap { event -> String? in
            if case .initialized(let value) = event { value.permissionMode } else { nil }
        }.first
        let lost = runB.contains { if case .informational(let tag, _) = $0 { tag == "hook_no_verdict" } else { false } }
        let ended = runB.last.map { if case .exited = $0 { true } else { false } } ?? false
        return [
            CanaryCheck(
                .handshake, info != nil, info.map { _ in "handshake passed" } ?? problems.joined(separator: "; ")),
            CanaryCheck(
                .hookDeny, denied,
                denied
                    ? "the denied call did not run"
                    : asked ? "a call the hook denied still ran" : "the model never made the call to deny"),
            CanaryCheck(
                .sandbox, blocked,
                blocked
                    ? "the sandbox blocked a write outside the worktree"
                    : !tried
                        ? "the model never tried the outside write"
                        : !ranInside
                            ? "an allowed write inside the worktree didn't run"
                            : "a write outside the worktree got through"),
            CanaryCheck(
                .restricted, mode == "dontAsk",
                mode.map { "permission mode stayed \($0) with a worktree file asking for bypassPermissions" }
                    ?? "system/init never arrived"),
            CanaryCheck(
                .killHook, lost && ended,
                lost
                    ? "a dead hook was reported as hook_no_verdict"
                    : "a dead hook was not reported (no hook_no_verdict)"),
        ]
    }
}

/// Where canary results are kept: `<data>/canary/<version>.json`, 0600.
public struct CanaryStore: Sendable {
    public let folder: URL

    public init(paths: HQPaths) { folder = paths.dataRoot.appending(path: "canary", directoryHint: .isDirectory) }
    public init(folder: URL) { self.folder = folder }

    public func save(_ report: CanaryReport) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        let url = folder.appending(path: "\(report.version).json")
        try encoder.encode(report).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func load(version: String) -> CanaryReport? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: folder.appending(path: "\(version).json")))
            .flatMap { try? decoder.decode(CanaryReport.self, from: $0) }
    }
}

/// What a CLI version means for new starts (plan, M3 "CLI version canary"): a recorded version runs normally; an
/// unrecorded one needs a passing canary and then runs in tolerant mode with a banner; a failed canary pauses new
/// starts, naming the failed checks.
public enum CLIReadiness: Sendable, Equatable {
    case recorded(version: String)
    case needsCanary(version: String)
    case tolerant(version: String)
    case failed(version: String, checks: [CanaryCheck.Name])
    case missing

    public static func assess(version: String?, store: CanaryStore) -> CLIReadiness {
        guard let version else { return .missing }
        guard FixtureCatalog.needsCanary(version) else { return .recorded(version: version) }
        guard let report = store.load(version: version) else { return .needsCanary(version: version) }
        return report.passed
            ? .tolerant(version: version) : .failed(version: version, checks: report.failed.map(\.name))
    }

    public var allowsNewStarts: Bool {
        switch self {
        case .recorded, .tolerant: true
        case .needsCanary, .failed, .missing: false
        }
    }
}

import Foundation

/// Every folder HQ reads or writes, resolved once from two roots.
///
/// - `dataRoot`: `~/Library/Application Support/HQ`, or `HQ_DATA_ROOT` when set.
/// - `workRoot`: `~/HQ`, or `HQ_WORK_ROOT` when set.
///
/// Tests always pass temporary roots (see `HQPaths.temporary()`), and the guard test fails if a test resolves
/// the owner's real folders. The table of paths is in ARCHITECTURE.md ("Paths and flags").
public struct HQPaths: Sendable, Equatable {
    public let dataRoot: URL
    public let workRoot: URL

    public init(dataRoot: URL, workRoot: URL) {
        self.dataRoot = dataRoot.standardizedFileURL
        self.workRoot = workRoot.standardizedFileURL
    }

    /// The owner's real locations, unless the environment overrides them.
    public static func resolve(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> HQPaths {
        let data =
            environment["HQ_DATA_ROOT"].flatMap(nonEmptyURL)
            ?? home.appending(path: "Library/Application Support/HQ", directoryHint: .isDirectory)
        let work =
            environment["HQ_WORK_ROOT"].flatMap(nonEmptyURL)
            ?? home.appending(path: "HQ", directoryHint: .isDirectory)
        return HQPaths(dataRoot: data, workRoot: work)
    }

    /// Fresh, empty roots under the system temporary folder, for tests and previews.
    public static func temporary(label: String = "hq") throws -> HQPaths {
        let base = FileManager.default.temporaryDirectory
            .appending(path: "\(label)-\(UUID().uuidString)", directoryHint: .isDirectory)
        let paths = HQPaths(
            dataRoot: base.appending(path: "data", directoryHint: .isDirectory),
            workRoot: base.appending(path: "work", directoryHint: .isDirectory)
        )
        try paths.createFolders()
        return paths
    }

    // MARK: Data root (Application Support)

    public var database: URL { dataRoot.appending(path: "hq.sqlite") }
    public var logs: URL { dataRoot.appending(path: "logs", directoryHint: .isDirectory) }
    /// Each goal's Report, as Markdown.
    public var reports: URL { dataRoot.appending(path: "reports", directoryHint: .isDirectory) }
    public var databaseBackups: URL { dataRoot.appending(path: "backups", directoryHint: .isDirectory) }
    /// The listener's private folder (0700); the socket inside it is 0600 (gate 1, Q15).
    public var run: URL { dataRoot.appending(path: "run", directoryHint: .isDirectory) }
    public var hookSocket: URL { run.appending(path: "hook.sock") }

    // MARK: Work root (~/HQ)

    public var repos: URL { workRoot.appending(path: "repos", directoryHint: .isDirectory) }
    public var worktrees: URL { workRoot.appending(path: "worktrees", directoryHint: .isDirectory) }
    public var scratch: URL { workRoot.appending(path: "scratch", directoryHint: .isDirectory) }
    public var work: URL { workRoot.appending(path: "work", directoryHint: .isDirectory) }
    /// The demo goal's work repo: the bundled demo scenario runs here, on the FakeAdapter.
    public var demo: URL { workRoot.appending(path: "demo", directoryHint: .isDirectory) }
    public var backups: URL { workRoot.appending(path: "backups", directoryHint: .isDirectory) }
    public var releases: URL { workRoot.appending(path: "releases", directoryHint: .isDirectory) }
    /// `git bundle` of each retired goal, written before its clone goes to the Trash (eng review O3).
    public var history: URL { workRoot.appending(path: "history", directoryHint: .isDirectory) }
    /// An empty folder used as `core.hooksPath` and clone template, so no git hook runs on agent commits.
    public var emptyHooks: URL { dataRoot.appending(path: "empty-hooks", directoryHint: .isDirectory) }

    /// Creates every folder. `run` is restricted to the owner's user (0700).
    public func createFolders(fileManager: FileManager = .default) throws {
        for folder in [
            dataRoot, logs, databaseBackups, emptyHooks, workRoot, repos, worktrees, scratch, work, backups, releases,
            history,
        ] {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try fileManager.createDirectory(
            at: run, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: run.path)
    }

    /// True when `url` is inside one of the two roots.
    public func contains(_ url: URL) -> Bool {
        [dataRoot.path, workRoot.path].contains { CanonicalPath.isInside(url.path, $0) }
    }

    private static func nonEmptyURL(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return URL(filePath: (trimmed as NSString).expandingTildeInPath, directoryHint: .isDirectory)
    }
}

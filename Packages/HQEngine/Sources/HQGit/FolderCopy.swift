import CryptoKit
import Foundation
import HQModel

/// File copies and removals in the owner's folder. Tests inject a failure at file N.
public protocol FileOps: Sendable {
    /// Copies `source` to `destination`, replacing it and creating parent folders.
    func copy(_ source: URL, to destination: URL) throws
    func remove(_ url: URL) throws
}

public struct SystemFileOps: FileOps {
    public init() {}

    public func copy(_ source: URL, to destination: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? manager.attributesOfItem(atPath: destination.path)) != nil { try manager.removeItem(at: destination) }
        try manager.copyItem(at: source, to: destination)
    }

    public func remove(_ url: URL) throws { try FileManager.default.removeItem(at: url) }
}

/// Limits on the scratch copy of a non-git folder (eng review E5).
public struct CopyLimits: Sendable, Equatable {
    public var maxBytes: Int64
    public var maxFiles: Int
    public var ignoredNames: Set<String>

    public static let standard = CopyLimits(
        maxBytes: 2 * 1024 * 1024 * 1024, maxFiles: 50_000,
        ignoredNames: ["node_modules", ".build", "DerivedData", ".git"])
}

/// A file the copy-back would write or delete in the owner's folder.
public struct CopyBackChange: Sendable, Equatable, Codable {
    public enum Action: String, Sendable, Codable { case write, delete }

    public var path: String
    public var action: Action
}

/// What the Merge card lists before the owner confirms.
public struct CopyBackPreview: Sendable, Equatable {
    public var changes: [CopyBackChange]
    /// Files the owner changed since the copy (or created where the goal also created one). Never overwritten.
    public var conflicts: [String]
}

public enum CopyBackOutcome: Sendable, Equatable {
    case copied([String])
    case conflicts([String])
    /// The copy stopped partway; the card lists both and offers Restore from backup.
    case partial(copied: [String], notCopied: [String], message: String)
}

/// Content hashes of every file at copy time: `~/HQ/repos/<goal>/copy-in.json`, outside every employee's folders.
struct CopyInManifest: Codable {
    var source: String
    var files: [String: String]
}

/// The copy-back transaction record, written before the first file is touched.
struct CopyBackManifest: Codable {
    enum State: String, Codable { case inProgress = "in_progress", complete, restored }

    struct Entry: Codable {
        var path: String
        var action: CopyBackChange.Action
        var hadOriginal: Bool
        var done: Bool
    }

    var goal: String
    var source: String
    var state: State
    var entries: [Entry]
}

extension HQGit {
    func copyOwnerFolder(goal: String, source: URL?) throws -> (URL, String) {
        guard let source else { throw HQGitError.notAGitRepo("(none)") }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw HQGitError.notAGitRepo(source.path)
        }
        let folder = paths.repos.appending(path: goal)
        let repo = folder.appending(path: "repo")
        try guardian.require(repo)
        guard !FileManager.default.fileExists(atPath: folder.path) else {
            throw HQGitError.alreadyExists(folder.path)
        }
        let files = try listFiles(in: source)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        var hashes: [String: String] = [:]
        for file in files {
            try SystemFileOps().copy(source.appending(path: file), to: repo.appending(path: file))
            hashes[file] = Self.hash(source.appending(path: file))
        }
        try Self.save(
            CopyInManifest(source: source.path, files: hashes), to: folder.appending(path: "copy-in.json"))
        try initRepo(repo)
        try git.run(["add", "--force", "-A", "."], in: repo)
        try git.run(["commit", "--allow-empty", "-q", "-m", "HQ copy of \(source.lastPathComponent)"], in: repo)
        return (repo, try git.run(["rev-parse", "HEAD"], in: repo).output)
    }

    /// Relative paths of the files and links to copy, within the limits. Secrets, build folders and anything over
    /// 50 MB are left out before they are opened (owner change 23).
    func listFiles(in source: URL) throws -> [String] { try walk(source).files }

    struct Walk {
        var files: [String] = []
        var leftOut = 0
        var bytes: Int64 = 0
    }

    func walk(_ source: URL) throws -> Walk {
        guard let walker = FileManager.default.enumerator(atPath: source.path) else { return Walk() }
        let patterns = Self.patterns(of: source)
        var files: [String] = []
        var left = 0
        var bytes: Int64 = 0
        while let path = walker.nextObject() as? String {
            let attributes = walker.fileAttributes ?? [:]
            let type = attributes[.type] as? FileAttributeType
            if copyLimits.ignoredNames.contains((path as NSString).lastPathComponent) {
                if type == .typeDirectory { walker.skipDescendants() }
                continue
            }
            if type == .typeDirectory, patterns.skipsFolder(path) {
                walker.skipDescendants()
                left += 1
                continue
            }
            guard type == .typeRegular || type == .typeSymbolicLink else { continue }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            guard patterns.why(path, bytes: size) == nil else {
                left += 1
                continue
            }
            files.append(path)
            bytes += size
            if files.count > copyLimits.maxFiles {
                throw HQGitError.copyLimit("more than \(copyLimits.maxFiles) files")
            }
            if bytes > copyLimits.maxBytes { throw HQGitError.copyLimit("more than \(copyLimits.maxBytes) bytes") }
        }
        return Walk(files: files.sorted(), leftOut: left, bytes: bytes)
    }

    /// SHA-256 of a file's bytes, or of a link's target; nil when nothing is there.
    static func hash(_ url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let data: Data
        if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return nil }
            data = Data(("link:" + target).utf8)
        } else {
            guard let contents = try? Data(contentsOf: url) else { return nil }
            data = contents
        }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func save(_ value: some Encodable, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    /// A path from git, joined to the owner's folder, refused if it would land outside it.
    func ownerFile(_ path: String, in source: URL) throws -> URL {
        let url = source.appending(path: path)
        guard !path.isEmpty, !path.split(separator: "/").contains("..") else { throw HQGitError.outsideHQ(url.path) }
        return url
    }

    // MARK: Copy-back

    /// The changed files and the three-way check: copy-time hash, the owner's current file, the goal's result.
    public func copyBackPreview(_ repo: GoalRepo) throws -> CopyBackPreview {
        guard repo.kind == .folder, let source = repo.source else {
            throw HQGitError.wrongKind(expected: .folder, actual: repo.kind)
        }
        let manifest = try Self.load(
            CopyInManifest.self, from: repo.repo.deletingLastPathComponent().appending(path: "copy-in.json"))
        let changes = try changes(repo)
        let conflicts = try changes.map(\.path).filter {
            Self.hash(try ownerFile($0, in: source)) != manifest.files[$0]
        }
        return CopyBackPreview(changes: changes, conflicts: conflicts)
    }

    /// After approval, copies the goal's changed files into the owner's folder as a transaction: the manifest is
    /// written first, every file it overwrites or deletes is backed up to `~/HQ/backups/<goal>/attempt-N/`, and
    /// progress is saved after each file. Files the owner changed are never overwritten.
    public func copyBack(_ repo: GoalRepo, approval: MergeApproval) throws -> CopyBackOutcome {
        guard approval.goal == repo.goal else { throw HQGitError.invalidName(approval.goal) }
        guard repo.kind == .folder, let source = repo.source else {
            throw HQGitError.wrongKind(expected: .folder, actual: repo.kind)
        }
        try requireAccess(source, toChange: true)
        // An unreconciled attempt blocks everything else: its half-copied files would otherwise look like owner
        // edits and hide the real state behind a conflict list.
        let goalBackups = paths.backups.appending(path: repo.goal)
        let attempts = try attemptFolders(goalBackups)
        if let last = attempts.last,
            try Self.load(CopyBackManifest.self, from: last.appending(path: "manifest.json")).state == .inProgress
        {
            throw HQGitError.copyBackNeedsReconcile(last.lastPathComponent)
        }
        let preview = try copyBackPreview(repo)
        guard preview.conflicts.isEmpty else { return .conflicts(preview.conflicts) }
        let attempt = goalBackups.appending(path: "attempt-\(attempts.count + 1)")
        try guardian.require(attempt)
        var manifest = CopyBackManifest(
            goal: repo.goal, source: source.path, state: .inProgress,
            entries: try preview.changes.map {
                let exists = FileManager.default.fileExists(atPath: try ownerFile($0.path, in: source).path)
                return CopyBackManifest.Entry(path: $0.path, action: $0.action, hadOriginal: exists, done: false)
            })
        let manifestURL = attempt.appending(path: "manifest.json")
        try Self.save(manifest, to: manifestURL)
        do {
            for entry in manifest.entries where entry.hadOriginal {
                try fileOps.copy(
                    try ownerFile(entry.path, in: source), to: attempt.appending(path: "files/\(entry.path)"))
            }
            for index in manifest.entries.indices {
                let entry = manifest.entries[index]
                let target = try ownerFile(entry.path, in: source)
                switch entry.action {
                case .write: try fileOps.copy(repo.goalWorktree.appending(path: entry.path), to: target)
                case .delete: try removeToTrash(target)
                }
                manifest.entries[index].done = true
                try Self.save(manifest, to: manifestURL)
            }
        } catch {
            try Self.save(manifest, to: manifestURL)
            return .partial(
                copied: manifest.entries.filter(\.done).map(\.path),
                notCopied: manifest.entries.filter { !$0.done }.map(\.path),
                message: git.redactor.redact(String(describing: error)))
        }
        manifest.state = .complete
        try Self.save(manifest, to: manifestURL)
        return .copied(manifest.entries.map(\.path))
    }

    /// Undoes the latest copy-back attempt from its manifest: overwritten files come back from the backup, and
    /// files the copy-back created are moved into the attempt's `removed/` folder (never deleted).
    @discardableResult
    public func restoreFromBackup(_ repo: GoalRepo) throws -> [String] {
        guard let source = repo.source else { throw HQGitError.wrongKind(expected: .folder, actual: repo.kind) }
        guard let attempt = try attemptFolders(paths.backups.appending(path: repo.goal)).last else { return [] }
        let manifestURL = attempt.appending(path: "manifest.json")
        var manifest = try Self.load(CopyBackManifest.self, from: manifestURL)
        guard manifest.state != .restored else { return [] }
        var restored: [String] = []
        for entry in manifest.entries.reversed() where entry.done {
            let target = try ownerFile(entry.path, in: source)
            if entry.hadOriginal {
                try SystemFileOps().copy(attempt.appending(path: "files/\(entry.path)"), to: target)
            } else if FileManager.default.fileExists(atPath: target.path) {
                try SystemFileOps().copy(target, to: attempt.appending(path: "removed/\(entry.path)"))
                try SystemFileOps().remove(target)
            }
            restored.append(entry.path)
        }
        manifest.state = .restored
        try Self.save(manifest, to: manifestURL)
        return restored.reversed()
    }

    /// A file the goal took away goes to the Trash, never away for good (owner change 23).
    func removeToTrash(_ target: URL) throws {
        guard (try? FileManager.default.attributesOfItem(atPath: target.path)) != nil else { return }
        try trash.trash(target)
    }

    func attemptFolders(_ goalBackups: URL) throws -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: goalBackups.path)) ?? []
        return names.compactMap { name -> (Int, URL)? in
            guard name.hasPrefix("attempt-"), let number = Int(name.dropFirst("attempt-".count)) else { return nil }
            return (number, goalBackups.appending(path: name))
        }.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

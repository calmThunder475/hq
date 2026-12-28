import CryptoKit
import Foundation
import HQModel

/// What a look at a folder says before anything is copied: shown to the owner before they add it.
public struct FolderLook: Sendable, Equatable {
    public var kind: WorkspaceKind
    public var files: Int
    public var bytes: Int64
    /// Files and folders HQ leaves out: secrets, build folders and caches, very big files.
    public var leftOut: Int
    /// The owner's uncommitted work, in a git project.
    public var uncommitted: Int
    public var branch: String?

    public init(
        kind: WorkspaceKind, files: Int, bytes: Int64, leftOut: Int, uncommitted: Int = 0, branch: String? = nil
    ) {
        (self.kind, self.files, self.bytes) = (kind, files, bytes)
        (self.leftOut, self.uncommitted, self.branch) = (leftOut, uncommitted, branch)
    }
}

/// Reads of a granted project that HQ makes itself, all on this Mac and without a model.
extension HQGit {
    /// Names and sizes only; no file is opened. The caller has the folder from the owner's own picker.
    public func look(at folder: URL) throws -> FolderLook {
        try attempt {
            let top = try git.runInOwnerRepo(["rev-parse", "--show-toplevel"], in: folder, allowFailure: true)
            let isTop = top.status == 0 && PathGuard.resolved(URL(filePath: top.output)) == PathGuard.resolved(folder)
            let head = try git.runInOwnerRepo(
                ["rev-parse", "--verify", "--quiet", "HEAD"], in: folder, allowFailure: true)
            guard isTop, head.status == 0 else {
                let found = try walk(folder)
                return FolderLook(
                    kind: .folder, files: found.files.count, bytes: found.bytes, leftOut: found.leftOut)
            }
            let patterns = Self.patterns(of: folder)
            let all = try git.runInOwnerRepo(["ls-tree", "-r", "-l", "-z", "--full-tree", "HEAD"], in: folder).stdout
                .split(separator: "\0").compactMap(Self.treeLine)
            let kept = all.filter { patterns.why($0.0, bytes: $0.1) == nil }
            let branch = try git.runInOwnerRepo(
                ["symbolic-ref", "--quiet", "--short", "HEAD"], in: folder, allowFailure: true)
            let status = try git.runInOwnerRepo(
                ["status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=normal"], in: folder)
            return FolderLook(
                kind: .git, files: kept.count, bytes: kept.reduce(0) { $0 + $1.1 }, leftOut: all.count - kept.count,
                uncommitted: status.stdout.split(separator: "\0").count,
                branch: branch.status == 0 ? branch.output : nil)
        }
    }

    /// Changes when the owner commits or, in a plain folder, changes a file. Local, and free.
    public func fingerprint(_ folder: URL, kind: WorkspaceKind) throws -> String {
        try requireAccess(folder)
        return try attempt {
            kind == .git
                ? try git.runInOwnerRepo(["rev-parse", "HEAD"], in: folder).output : try files(fingerprint: folder)
        }
    }

    /// Names, sizes and times; no file is opened.
    func files(fingerprint folder: URL) throws -> String {
        var sum = SHA256()
        for file in try walk(folder).files {
            let attributes = try? FileManager.default.attributesOfItem(atPath: folder.appending(path: file).path)
            let time = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
            sum.update(data: Data("\(file)|\(size)|\(time)\n".utf8))
        }
        return sum.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The history, open branches, uncommitted file names and open notes of a git project, in words for a prompt. The
    /// names of left-out files aren't in it.
    public func facts(_ repo: GoalRepo, since: String? = nil) throws -> String {
        guard let source = repo.source else { return "" }
        try requireAccess(source)
        let patterns = repo.leftOut ?? Self.patterns(of: source)
        guard repo.kind == .git else {
            let files = try walk(source).files
            let dated = files.map { file -> (String, Date) in
                let attributes = try? FileManager.default.attributesOfItem(atPath: source.appending(path: file).path)
                return (file, attributes?[.modificationDate] as? Date ?? .distantPast)
            }.sorted { $0.1 > $1.1 }
            let day = Date.ISO8601FormatStyle().year().month().day()
            let newest = dated.prefix(15).map { "- \($0.0) (\($0.1.formatted(day)))" }
            return "Files changed most recently:\n" + newest.joined(separator: "\n")
        }
        return try attempt {
            var parts: [String] = []
            func add(_ title: String, _ lines: [String]) {
                if !lines.isEmpty { parts.append("\(title):\n" + lines.map { "- \($0)" }.joined(separator: "\n")) }
            }
            let base = repo.baseCommit
            add("Newest commits", try git.run(["log", "-20", "--format=%h %cs %s", base], in: repo.repo).lines)
            if let since, since.allSatisfy(\.isHexDigit), !since.isEmpty {
                let range = try git.run(
                    ["diff", "--name-status", "--no-renames", since, base], in: repo.repo, allowFailure: true)
                let changed = range.lines.filter { patterns.why(String($0.dropFirst(2))) == nil }
                if range.status == 0 { add("Changed since your last brief", Array(changed.prefix(60))) }
            }
            let branches = try git.runInOwnerRepo(
                [
                    "for-each-ref", "--sort=-committerdate", "--count=15",
                    "--format=%(refname:short) (%(committerdate:short))",
                    "refs/heads",
                ], in: source)
            add("Branches", branches.lines)
            let waiting = try uncommitted(in: source)
            add("Files with uncommitted changes (their contents aren't in your copy)", Array(waiting.prefix(30)))
            let notes = try git.run(
                ["grep", "-n", "-I", "-w", "-E", "TODO|FIXME", base], in: repo.repo, allowFailure: true)
            let open = notes.lines.map { String($0.dropFirst(base.count + 1)) }.filter {
                patterns.why(String($0.prefix { $0 != ":" })) == nil
            }
            add("TODO and FIXME notes (\(open.count))", open.prefix(40).map { String($0.prefix(160)) })
            return git.redactor.redact(parts.joined(separator: "\n\n"))
        }
    }

    static func treeLine(_ line: Substring) -> (String, Int64)? {
        guard let tab = line.firstIndex(of: "\t") else { return nil }
        let size = line[..<tab].split(whereSeparator: \.isWhitespace).last.flatMap { Int64($0) } ?? 0
        return (String(line[line.index(after: tab)...]), size)
    }
}

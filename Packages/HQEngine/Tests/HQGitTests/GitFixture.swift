import Foundation
import HQModel

@testable import HQGit

/// A temporary HQ (data and work roots), an owner folder outside it, and helpers to run git as the owner.
struct GitFixture {
    let paths: HQPaths
    let ownerRoot: URL
    let trashFolder: URL
    let git: HQGit
    let raw: Git

    init(policy: WorkspacePolicy = WorkspacePolicy(), fileOps: any FileOps = SystemFileOps()) throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "hq-git-\(UUID().uuidString)")
        paths = HQPaths(dataRoot: base.appending(path: "data"), workRoot: base.appending(path: "HQ"))
        try paths.createFolders()
        ownerRoot = base.appending(path: "owner")
        trashFolder = base.appending(path: "Trash")
        try FileManager.default.createDirectory(at: ownerRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trashFolder, withIntermediateDirectories: true)
        git = HQGit(
            paths: paths, redactor: Redactor(), policy: policy, trash: FolderTrash(folder: trashFolder),
            lockProbe: FixedLockProbe(held: false), fileOps: fileOps)
        raw = Git(redactor: Redactor(), emptyHooks: paths.emptyHooks)
    }

    /// An owner repo with one commit on `main`, its own identity, and a pre-commit hook that leaves a marker.
    func ownerRepo(_ name: String = "app") throws -> URL {
        let repo = ownerRoot.appending(path: name)
        try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
        try owner(["init", "-q", "-b", "main"], in: repo)
        try owner(["config", "user.name", "Owner"], in: repo)
        try owner(["config", "user.email", "owner@example.invalid"], in: repo)
        try owner(["config", "commit.gpgsign", "false"], in: repo)
        try write("hello\n", to: repo.appending(path: "README.md"))
        try write("let x = 1\n", to: repo.appending(path: "Sources/App.swift"))
        try owner(["add", "-A"], in: repo)
        try owner(["commit", "-q", "-m", "first"], in: repo)
        let hook = repo.appending(path: ".git/hooks/pre-commit")
        try write("#!/bin/sh\ntouch \"\(ownerRoot.path)/HOOK-RAN\"\nexit 1\n", to: hook)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        return repo
    }

    @discardableResult
    func owner(_ arguments: [String], in directory: URL) throws -> GitResult {
        try raw.runInOwnerRepo(arguments, in: directory)
    }

    /// Commits in an HQ worktree the way an agent would (HQ's config, hooks disabled).
    func commit(_ text: String, to path: String, in worktree: URL, message: String = "work") throws {
        try write(text, to: worktree.appending(path: path))
        try raw.run(["add", "-A"], in: worktree)
        try raw.run(["commit", "-q", "-m", message], in: worktree)
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap { String(bytes: $0, encoding: .utf8) }
    }

    /// Every file under a folder with its bytes, to prove a folder was left untouched.
    static func snapshot(_ root: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        guard let walker = FileManager.default.enumerator(atPath: root.path) else { return result }
        while let path = walker.nextObject() as? String {
            if walker.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                result[path] = try Data(contentsOf: root.appending(path: path))
            }
        }
        return result
    }
}

struct FolderTrash: Trash {
    let folder: URL

    func trash(_ url: URL) throws {
        try FileManager.default.moveItem(at: url, to: folder.appending(path: UUID().uuidString))
    }
}

struct FixedLockProbe: LockProbe {
    let held: Bool
    func isHeld(_ url: URL) -> Bool { held }
}

/// Fails the Nth copy into the owner's folder (counting from 1).
struct FailingFileOps: FileOps {
    let ownerRoot: URL
    let failAt: Int
    let counter = Counter()

    func copy(_ source: URL, to destination: URL) throws {
        if destination.path.hasPrefix(ownerRoot.path), counter.next() == failAt {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        try SystemFileOps().copy(source, to: destination)
    }

    func remove(_ url: URL) throws { try SystemFileOps().remove(url) }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

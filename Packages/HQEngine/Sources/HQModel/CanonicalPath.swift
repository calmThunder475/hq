import Darwin
import Foundation

/// One spelling per file, so two paths compare the same whether or not the file exists yet. Foundation's
/// `standardizedFileURL` drops `/private` only from paths that exist, which made a new file in a worktree under
/// `/private/tmp` look as if it were outside it (M4 live check). Links are followed component by component, a
/// dangling one included, so a link in a worktree can't pass for the file it points to.
public enum CanonicalPath {
    static let maxLinks = 40

    /// `path` must be absolute. `.` and `..` are taken out as text first, as the CLI's file tools do.
    public static func resolve(_ path: String) -> String {
        var pending = Array(components(lexical(path)).reversed())
        var done: [String] = []
        var links = 0
        while let next = pending.popLast() {
            if next == ".." {
                _ = done.popLast()
                continue
            }
            let here = "/" + (done + [next]).joined(separator: "/")
            guard links < maxLinks, let target = destination(of: here) else {
                done.append(next)
                continue
            }
            links += 1
            if target.hasPrefix("/") { done = [] }
            pending += components(target).reversed()
        }
        return "/" + done.joined(separator: "/")
    }

    /// The path with `.`, `..` and doubled slashes taken out, without looking at the disk.
    public static func lexical(_ path: String) -> String {
        var parts: [String] = []
        for part in components(path) {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    public static func isInside(_ path: String, _ root: String) -> Bool {
        let (path, root) = (resolve(path), resolve(root))
        return path == root || path.hasPrefix(root == "/" ? root : root + "/")
    }

    private static func components(_ path: String) -> [String] {
        path.split(separator: "/").map(String.init).filter { $0 != "." }
    }

    private static func destination(of path: String) -> String? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFLNK else { return nil }
        return try? FileManager.default.destinationOfSymbolicLink(atPath: path)
    }
}

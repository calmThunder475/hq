import Foundation
import HQModel

/// The second lock on the owner's secrets (owner change 23). HQ's copy of a project doesn't hold them; a call that names
/// one still stops here, in code, before anything runs, and the owner's yes is for that file and that task.
public enum LeftOutFiles {
    public static let rule = "file:ask:left-out"

    public struct Named: Sendable, Equatable {
        /// Its path in the project.
        public var path: String
        public var why: LeftOut.Why
    }

    /// The left-out files a call names that the owner hasn't allowed for this task.
    public static func named(by call: ToolCall, scope: RunScope) -> [Named] {
        guard let leftOut = scope.leftOut else { return [] }
        return call.tool == "Bash"
            ? named(inCommand: call.command ?? "", leftOut, scope) : named(inFields: call, leftOut, scope)
    }

    private static func named(inCommand command: String, _ leftOut: LeftOut, _ scope: RunScope) -> [Named] {
        var found: [Named] = []
        for word in command.split(whereSeparator: { " \t\n\"'`()<>|&;${}".contains($0) }) {
            guard let file = leftOut.secret(inWord: String(word)), !codeNames.contains(where: file.hasPrefix),
                let path = inside(file, scope), !scope.allowedFiles.contains(path),
                !found.contains(where: { $0.path == path })
            else { continue }
            found.append(Named(path: path, why: .secret))
        }
        return found
    }

    private static func named(inFields call: ToolCall, _ leftOut: LeftOut, _ scope: RunScope) -> [Named] {
        let keys = ["file_path", "notebook_path", "path", "glob", "pattern"]
        return keys.compactMap { key -> Named? in
            guard let text = call.input.field(key)?.stringValue else { return nil }
            // A search's pattern is only a file when it looks for files.
            if key == "pattern", call.tool != "Glob" { return nil }
            guard let path = inside(text, scope), !scope.allowedFiles.contains(path) else { return nil }
            if leftOut.isSecret(path) { return Named(path: path, why: .secret) }
            guard key.hasSuffix("path"), let source = scope.source,
                !FileManager.default.fileExists(atPath: scope.worktree.appending(path: path).path)
            else { return nil }
            // Not in the copy, but in the owner's folder: a big file, or one from a build folder.
            let size = (try? FileManager.default.attributesOfItem(atPath: source.appending(path: path).path)[.size])
            guard let bytes = (size as? NSNumber)?.int64Value, let why = leftOut.why(path, bytes: bytes) else {
                return nil
            }
            return Named(path: path, why: why)
        }
    }

    /// Code that reads like a file name.
    static let codeNames = ["process.env", "import.meta.env", "Deno.env", "os.env"]

    /// The path inside the project, or nil for one that is somewhere else (the other rules hold there).
    private static func inside(_ text: String, _ scope: RunScope) -> String? {
        let whole = CanonicalPath.resolve(scope.resolve(text, cwd: scope.worktree.path))
        let root = CanonicalPath.resolve(scope.worktree.path) + "/"
        guard whole.hasPrefix(root) else { return nil }
        let path = String(whole.dropFirst(root.count))
        return path.isEmpty ? nil : path
    }

    static func reason(_ files: [Named]) -> String {
        files.map { "HQ left \($0.path) out of its copy, because \($0.why.words)" }.joined(separator: "; ")
    }
}

extension DecisionEngine {
    /// A refusal stays a refusal; anything else that names a left-out file becomes the owner's to decide.
    static func leftOutRule(_ call: ToolCall, scope: RunScope, otherwise: Verdict) -> Verdict {
        if case .deny = otherwise { return otherwise }
        let files = LeftOutFiles.named(by: call, scope: scope)
        guard !files.isEmpty else { return otherwise }
        return .ask(rule: LeftOutFiles.rule, reason: LeftOutFiles.reason(files))
    }
}

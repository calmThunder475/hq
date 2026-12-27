import Foundation
import HQApprovals
import HQModel

/// What an approval card shows for a held call: the exact command or file path, and for a file tool a short
/// preview of the change (or what a search looks for).
enum ApprovalText {
    static let maxLines = 12
    static let maxWidth = 160

    static func summary(tool: String, input: JSONValue, scope: RunScope) -> String {
        guard let path = path(tool: tool, input: input) else {
            return String((input["command"]?.stringValue ?? tool).prefix(200))
        }
        // The whole path, never cut; a line break in a file name can't fake a second line.
        let named = visible(scope.resolve(path, cwd: scope.worktree.path))
        let real = visible(CanonicalPath.resolve(scope.resolve(path, cwd: scope.worktree.path)))
        // macOS's own `/tmp` and `/var` links aren't worth a mention; any other link is.
        return real == named || real == "/private" + named ? named : "\(named) → \(real)"
    }

    /// Nil when there is nothing to preview (a Bash command is already shown whole).
    static func preview(tool: String, input: JSONValue) -> String? {
        switch tool {
        case "Write": return input["content"]?.stringValue.map { lines($0, mark: "+") }
        case "NotebookEdit": return input["new_source"]?.stringValue.map { lines($0, mark: "+") }
        case "Edit": return change(input)
        case "MultiEdit":
            guard case .array(let edits)? = input["edits"] else { return nil }
            let shown = edits.prefix(3).compactMap(change).joined(separator: "\n")
            return edits.count > 3 ? shown + "\n… \(edits.count - 3) more edits" : shown
        case "Glob", "Grep": return input["pattern"]?.stringValue.map { "Looks for: \(cut(visible($0)))" }
        default: return nil
        }
    }

    static func path(tool: String, input: JSONValue) -> String? {
        switch tool {
        case "Write", "Edit", "MultiEdit", "Read": input["file_path"]?.stringValue
        case "NotebookEdit": input["notebook_path"]?.stringValue
        case "Glob", "Grep": input["path"]?.stringValue
        default: nil
        }
    }

    private static func change(_ input: JSONValue) -> String? {
        guard let old = input["old_string"]?.stringValue, let new = input["new_string"]?.stringValue else {
            return nil
        }
        return [
            old.isEmpty ? nil : lines(old, mark: "−", limit: 6), new.isEmpty ? nil : lines(new, mark: "+", limit: 6),
        ]
        .compactMap { $0 }.joined(separator: "\n")
    }

    private static func lines(_ text: String, mark: String, limit: Int = maxLines) -> String {
        var all = text.components(separatedBy: "\n")
        if all.count > 1, all.last == "" { all.removeLast() }
        var shown = all.prefix(limit).map { "\(mark) \(cut(visible($0)))" }
        if all.count > limit {
            let more = all.count - limit
            shown.append("… \(more) more \(more == 1 ? "line" : "lines")")
        }
        return shown.joined(separator: "\n")
    }

    private static func cut(_ line: String) -> String {
        line.count > maxWidth ? line.prefix(maxWidth) + "…" : line
    }

    /// Control and direction-changing characters are shown as `�`, so a card reads as what it is.
    private static func visible(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar in
                    let hidden = [.control, .format, .lineSeparator, .paragraphSeparator]
                        .contains(scalar.properties.generalCategory)
                    return hidden && scalar != "\t" ? "\u{FFFD}" : scalar
                }))
    }
}

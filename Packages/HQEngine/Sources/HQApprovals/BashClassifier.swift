import Foundation

/// How the hook decides Bash (design doc, "How the hook decides Bash"): the command is tokenized, split into
/// simple commands (substitutions included), and each one is judged on its own against the deny-outright, Inbox
/// and auto-allow tables. The strictest part decides. Anything HQ can't parse goes to the Inbox.
///
/// Paths that HQ can't know statically (`"$X/file"`) are left to the Bash sandbox, which confines reads and writes
/// for every command (spike run 11); `rm` and `cd` are the exceptions and ask instead.
public struct BashClassifier: Sendable {
    let scope: RunScope

    public init(scope: RunScope) { self.scope = scope }

    public static func classify(_ command: String, scope: RunScope) -> Verdict {
        BashClassifier(scope: scope).classify(command)
    }

    public func classify(_ command: String) -> Verdict {
        let script: ShellScript
        do {
            script = try ShellLexer.parse(command)
        } catch {
            return .ask(rule: "bash:ask:unparsed", reason: "HQ couldn't parse the command (\(error))")
        }
        if let construct = script.allUnsupported.first {
            return .ask(rule: "bash:ask:unparsed", reason: "the command uses a \(construct)")
        }
        var walk = Walk(cwd: scope.worktree.path, variables: scope.variables.mapValues { Optional($0) })
        return classify(script, walk: &walk)
    }

    /// The shell state HQ tracks through a command: the working folder (nil once unknown) and the variables it
    /// can resolve (nil values are set from something dynamic).
    struct Walk {
        var cwd: String?
        var variables: [String: String?]
    }

    /// A word after resolving the variables HQ knows.
    struct Arg {
        var text: String
        var dynamic: Bool
        var glob: Bool

        var isFlag: Bool { text.hasPrefix("-") && text.count > 1 && !dynamic }
    }

    static let allowed = Verdict.allow(rule: "bash-table:auto-allow")

    func classify(_ script: ShellScript, walk: inout Walk) -> Verdict {
        var verdict = Self.allowed
        for command in script.commands {
            verdict = verdict.stricter(classify(command, walk: &walk))
        }
        return verdict
    }

    func classify(_ command: SimpleCommand, walk: inout Walk) -> Verdict {
        var verdict = Self.allowed
        // Substitutions run first and are judged on their own, in a copy of the state.
        let words =
            command.words + command.assignments.map(\.value) + command.redirects.compactMap(\.target)
            + command.redirects.compactMap(\.body)
        for script in words.flatMap(\.substitutions) {
            var inner = walk
            verdict = verdict.stricter(classify(script, walk: &inner))
        }
        let raw = words.map(\.raw).joined(separator: " ")
        if scope.namesListener(raw) {
            return .deny(rule: "bash:deny:listener", denial: .outright("Connecting to HQ's listener"))
        }
        for redirect in command.redirects { verdict = verdict.stricter(check(redirect, walk: walk)) }
        if command.words.isEmpty {
            for assignment in command.assignments {
                walk.variables[assignment.name] = resolveOptional(assignment.value, walk: walk)
            }
            return verdict
        }
        if let risky = command.assignments.first(where: { Self.isRiskyVariable($0.name) }) {
            verdict = verdict.stricter(
                .ask(rule: "bash:ask:env-prefix", reason: "it sets \(risky.name) for the command"))
        }
        if command.background {
            verdict = verdict.stricter(.ask(rule: "bash:ask:background", reason: "it starts a background process"))
        }
        let args = command.words.map { resolve($0, walk: walk) }
        return verdict.stricter(rules(args, piped: command.pipedFrom, walk: &walk))
    }

    // MARK: Words

    func resolve(_ word: ShellWord, walk: Walk) -> Arg {
        var arg = Arg(text: "", dynamic: false, glob: false)
        for part in word.parts {
            switch part {
            case .literal(let text, let quoted):
                arg.text += text
                if !quoted, text.contains(where: { "*?[".contains($0) }) { arg.glob = true }
            case .variable(let name):
                if let known = walk.variables[name], let value = known {
                    arg.text += value
                } else {
                    arg.text += "$\(name)"
                    arg.dynamic = true
                }
            case .substitution:
                arg.text += "$(…)"
                arg.dynamic = true
            case .dynamic(let text):
                arg.text += text
                arg.dynamic = true
            }
        }
        return arg
    }

    func resolveOptional(_ word: ShellWord, walk: Walk) -> String? {
        let arg = resolve(word, walk: walk)
        return arg.dynamic ? nil : arg.text
    }

    static func isRiskyVariable(_ name: String) -> Bool {
        let exact: Set = [
            "PATH", "HOME", "SHELL", "BASH_ENV", "ENV", "ZDOTDIR", "IFS", "PYTHONPATH", "PYTHONSTARTUP",
            "NODE_OPTIONS", "RUBYOPT", "PERL5OPT", "PROMPT_COMMAND",
        ]
        return exact.contains(name) || name.hasPrefix("LD_") || name.hasPrefix("DYLD_") || name.hasPrefix("GIT_")
            || name.lowercased().hasSuffix("_proxy")
    }

    // MARK: Paths

    /// An argument that names a file: it has a slash, starts with `~`, or is `.` or `..`.
    static func looksLikePath(_ text: String) -> Bool {
        text.contains("/") || text.hasPrefix("~") || text == "." || text == ".."
    }

    /// The part of a glob that is fixed: `docs/*.md` is checked as `docs`.
    static func staticPrefix(_ arg: Arg) -> String {
        guard arg.glob, let star = arg.text.firstIndex(where: { "*?[".contains($0) }) else { return arg.text }
        let head = arg.text[..<star]
        guard let slash = head.lastIndex(of: "/") else { return "." }
        return String(head[...slash])
    }

    /// Nil when the path is fine (or dynamic and left to the sandbox); otherwise the verdict for it.
    func check(_ arg: Arg, _ access: RunScope.Access, walk: Walk, strictDynamic: Bool = false) -> Verdict? {
        var text = arg.text
        if text.hasPrefix("--"), let equals = text.firstIndex(of: "=") {
            text = String(text[text.index(after: equals)...])
        }
        if arg.dynamic {
            return strictDynamic
                ? .ask(rule: "bash:ask:dynamic-path", reason: "HQ can't tell which path \(arg.text) names") : nil
        }
        let fixed = Self.staticPrefix(Arg(text: text, dynamic: false, glob: arg.glob))
        guard fixed.hasPrefix("/") || fixed.hasPrefix("~") || walk.cwd != nil else {
            return strictDynamic ? .ask(rule: "bash:ask:dynamic-path", reason: "the folder is unknown") : nil
        }
        let path = scope.resolve(fixed, cwd: walk.cwd ?? scope.worktree.path)
        if access == .write, scope.isClaudeSettings(path) {
            return .deny(rule: "bash:deny:claude-settings", denial: .outright("Changing the owner's Claude settings"))
        }
        guard !scope.allows(path, access) else { return nil }
        return .ask(rule: "bash:ask:path-outside", reason: "\(path) is outside the workspace")
    }

    /// Read checks on every argument that looks like a path.
    func readChecks(_ args: ArraySlice<Arg>, walk: Walk) -> Verdict {
        var verdict = Self.allowed
        for arg in args where (Self.looksLikePath(arg.text) || arg.text.contains("=/")) {
            if let found = check(arg, .read, walk: walk) { verdict = verdict.stricter(found) }
        }
        return verdict
    }

    func check(_ redirect: Redirect, walk: Walk) -> Verdict {
        guard let target = redirect.target, redirect.symbol != "<<<" else { return Self.allowed }
        let arg = resolve(target, walk: walk)
        let access: RunScope.Access = redirect.symbol == "<" ? .read : .write
        return check(arg, access, walk: walk) ?? Self.allowed
    }
}

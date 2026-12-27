import Foundation
import HQModel

extension BashClassifier {
    static let readOnly: Set = [
        "ls", "cat", "head", "tail", "wc", "grep", "egrep", "fgrep", "rg", "find", "tree", "stat", "file", "du",
        "diff", "cmp", "comm", "sort", "uniq", "cut", "tr", "paste", "fold", "fmt", "rev", "nl", "column", "jq",
        "basename", "dirname", "realpath", "readlink", "shasum", "md5", "sha256sum", "xxd", "od", "strings",
        "echo", "printf", "pwd", "true", "false", "test", "[", "[[", "date", "whoami", "id", "uname", "sleep",
        "seq", "expr", "sed", "which", "type", "printenv",
    ]
    static let builtins: Set = [
        "set", "unset", "export", "shift", "exit", "return", ":", "read", "local", "wait", "break", "continue",
    ]
    static let writers: Set = ["mkdir", "touch", "cp", "mv", "rm", "rmdir", "tee", "chmod"]
    static let shells: Set = ["sh", "bash", "zsh", "dash", "ksh", "fish", "csh", "tcsh"]
    static let network: Set = [
        "curl", "wget", "ssh", "scp", "sftp", "rsync", "nc", "ncat", "netcat", "telnet", "ftp", "socat", "http",
        "https",
    ]
    /// Package managers, and the subcommands that install (nil: every use).
    static let installers: [String: Set<String>?] = [
        "npm": ["install", "i", "add", "ci", "update", "exec", "x"], "pnpm": ["install", "i", "add", "update", "dlx"],
        "yarn": ["add", "install", "up", "dlx"], "bun": ["add", "install", "i", "x"], "npx": nil, "bunx": nil,
        "pip": ["install"], "pip3": ["install"], "pipx": nil, "uv": ["add", "pip", "tool", "sync"],
        "poetry": ["add", "install"], "brew": nil, "port": nil, "apt": nil, "apt-get": nil,
        "cargo": ["add", "install"], "gem": ["install"], "go": ["install", "get"],
        "composer": ["require", "install"], "mas": nil,
    ]
    /// Keywords that start a command without being one (`if`, `then`, `do`).
    static let leadingKeywords: Set = ["if", "then", "elif", "else", "do", "while", "until", "!", "{", "time"]
    static let closingKeywords: Set = ["fi", "done", "}"]

    func rules(_ words: [Arg], piped: Bool, walk: inout Walk) -> Verdict {
        var args = ArraySlice(words)
        while let first = args.first, Self.leadingKeywords.contains(first.text), !first.dynamic { args.removeFirst() }
        guard let first = args.first else { return Self.allowed }
        if Self.closingKeywords.contains(first.text), args.count == 1 { return Self.allowed }
        if args.contains(where: { $0.text.contains("--dangerously") }) {
            return .deny(rule: "bash:deny:dangerously", denial: .outright("A --dangerously flag"))
        }
        if first.dynamic {
            return .ask(rule: "bash:ask:dynamic-command", reason: "HQ can't tell which program \(first.text) runs")
        }
        let base = URL(filePath: first.text).lastPathComponent
        if let gstack = scope.gstackBin, first.text.hasPrefix("/") || first.text.hasPrefix("~") {
            let path = scope.resolve(first.text, cwd: walk.cwd ?? scope.worktree.path)
            if CanonicalPath.isInside(path, gstack.path) { return readChecks(args.dropFirst(), walk: walk) }
        }
        if piped, Self.shells.contains(base) {
            return .ask(rule: "bash:ask:shell-pipe", reason: "it pipes into \(base)")
        }
        if let special = special(base, args, piped: piped, walk: &walk) { return special }
        return table(base, args, walk: &walk)
    }

    /// Commands with rules of their own: administrators, git and gh, code runners, keywords and wrappers.
    func special(_ base: String, _ args: ArraySlice<Arg>, piped: Bool, walk: inout Walk) -> Verdict? {
        switch base {
        case "sudo", "doas", "su":
            return .deny(rule: "bash:deny:sudo", denial: .outright("Running as administrator (\(base))"))
        case "git": return git(args.dropFirst(), walk: &walk)
        case "gh": return gh(args.dropFirst())
        case "eval", "source", ".", "exec":
            return .ask(rule: "bash:ask:eval", reason: "\(base) runs code HQ can't check")
        case "for":
            if args.count > 1 { walk.variables[args[args.startIndex + 1].text] = .some(nil) }
            return Self.allowed
        case "case", "select", "function", "coproc", "trap", "alias":
            return .ask(rule: "bash:ask:unparsed", reason: "the command uses \(base)")
        case "cd": return cd(args.dropFirst(), walk: &walk)
        case "nohup", "command", "builtin", "nice", "timeout", "env":
            return wrapper(base, args.dropFirst(), piped: piped, walk: &walk)
        default: return nil
        }
    }

    /// The tables: network tools and installs ask; the toolchain, builtins, read-only and file commands are
    /// allowed when their paths are; anything else asks.
    func table(_ base: String, _ args: ArraySlice<Arg>, walk: inout Walk) -> Verdict {
        if Self.network.contains(base) {
            return .ask(rule: "bash:ask:network", reason: "\(base) reaches the network")
        }
        if let subcommands = Self.installers[base] {
            let sub = args.dropFirst().first { !$0.isFlag }?.text
            if subcommands == nil || sub.map({ subcommands?.contains($0) == true }) == true {
                return .ask(rule: "bash:ask:install", reason: "it installs packages (\(base))")
            }
        }
        if let toolchain = scope.toolchain.first(where: { prefix in
            prefix.count <= args.count && zip(prefix, args).allSatisfy { $0 == $1.text }
        }) {
            return readChecks(args.dropFirst(toolchain.count), walk: walk)
        }
        if Self.builtins.contains(base) {
            if base == "export" { export(args.dropFirst(), walk: &walk) }
            return Self.allowed
        }
        if Self.readOnly.contains(base) { return readOnlyCommand(base, args, walk: walk) }
        if Self.writers.contains(base) { return writer(base, args.dropFirst(), walk: walk) }
        return .ask(rule: "bash:ask:unmatched", reason: "\(base) isn't on HQ's list of safe commands")
    }

    func export(_ args: ArraySlice<Arg>, walk: inout Walk) {
        for arg in args where arg.text.contains("=") {
            let parts = arg.text.split(separator: "=", maxSplits: 1).map(String.init)
            walk.variables[parts[0]] = arg.dynamic ? .some(nil) : (parts.count > 1 ? parts[1] : "")
        }
    }

    func readOnlyCommand(_ base: String, _ args: ArraySlice<Arg>, walk: Walk) -> Verdict {
        let rest = args.dropFirst()
        if base == "echo" || base == "printf" { return Self.allowed }
        if base == "find",
            rest.contains(where: {
                ["-exec", "-execdir", "-ok", "-okdir", "-delete", "-fprint", "-fprint0", "-fprintf", "-fls"]
                    .contains($0.text)
            })
        {
            return .ask(rule: "bash:ask:find-exec", reason: "find with -exec or -delete runs or removes things")
        }
        if base == "rg", rest.contains(where: { $0.text.hasPrefix("--pre") }) {
            return .ask(rule: "bash:ask:unmatched", reason: "rg --pre runs a program")
        }
        if base == "sed", rest.contains(where: { $0.text.hasPrefix("-i") || $0.text.hasPrefix("--in-place") }) {
            return writer("sed", rest, walk: walk)
        }
        return readChecks(rest, walk: walk)
    }

    func writer(_ base: String, _ args: ArraySlice<Arg>, walk: Walk) -> Verdict {
        var operands = args.filter { !$0.isFlag }
        if base == "chmod" || base == "sed", !operands.isEmpty { operands.removeFirst() }  // the mode or script
        var verdict = Self.allowed
        for (position, arg) in operands.enumerated() {
            let isSource = base == "cp" && position < operands.count - 1
            if base == "rm" || base == "rmdir" {
                if let found = removal(arg, walk: walk) { verdict = verdict.stricter(found) }
            } else if let found = check(arg, isSource ? .read : .write, walk: walk) {
                verdict = verdict.stricter(found)
            }
        }
        return verdict
    }

    /// `rm` outside the workspace is refused outright; `rm` of something HQ can't see, of the worktree itself or of
    /// its `.git`, asks.
    func removal(_ arg: Arg, walk: Walk) -> Verdict? {
        if let found = check(arg, .write, walk: walk, strictDynamic: true) {
            guard case .ask(rule: "bash:ask:path-outside", _) = found else { return found }
            return .deny(rule: "bash:deny:rm-outside", denial: .outright("Removing files outside your worktree"))
        }
        let path = CanonicalPath.resolve(
            scope.resolve(Self.staticPrefix(arg), cwd: walk.cwd ?? scope.worktree.path))
        let worktree = CanonicalPath.resolve(scope.worktree.path)
        if path == worktree || path == worktree + "/.git" {
            return .ask(rule: "bash:ask:rm-worktree", reason: "it removes the worktree or its .git")
        }
        return nil
    }

    func cd(_ args: ArraySlice<Arg>, walk: inout Walk) -> Verdict {
        guard let target = args.first(where: { !$0.isFlag }) else {
            return .ask(rule: "bash:ask:path-outside", reason: "cd with no folder goes to the home folder")
        }
        if target.dynamic || target.text == "-" {
            walk.cwd = nil
            return Self.allowed
        }
        if let found = check(target, .read, walk: walk) { return found }
        walk.cwd = scope.resolve(target.text, cwd: walk.cwd ?? scope.worktree.path)
        return Self.allowed
    }

    func wrapper(_ base: String, _ args: ArraySlice<Arg>, piped: Bool, walk: inout Walk) -> Verdict {
        var rest = args
        switch base {
        case "command", "type":
            if rest.first.map({ $0.text == "-v" || $0.text == "-V" }) == true { return Self.allowed }
        case "env":
            if let verdict = envPrefix(&rest) { return verdict }
        case "timeout", "nice": Self.skipOptions(of: base, &rest)
        default: break
        }
        return rest.isEmpty ? Self.allowed : rules(Array(rest), piped: piped, walk: &walk)
    }

    /// `timeout [options] duration command`, `nice [-n N] command`: what's left is the command.
    static func skipOptions(of base: String, _ rest: inout ArraySlice<Arg>) {
        if base == "timeout" {
            while rest.first?.isFlag == true { rest.removeFirst() }
            if !rest.isEmpty { rest.removeFirst() }  // the duration
        } else if rest.first?.text == "-n" {
            rest = rest.dropFirst(2)
        } else if rest.first?.isFlag == true {
            rest.removeFirst()
        }
    }

    /// `env NAME=value … command`: risky variables ask, options ask, and the command is judged on its own.
    func envPrefix(_ rest: inout ArraySlice<Arg>) -> Verdict? {
        while let next = rest.first, next.text.contains("="), !next.isFlag {
            let name = String(next.text.split(separator: "=", maxSplits: 1)[0])
            if Self.isRiskyVariable(name) {
                return .ask(rule: "bash:ask:env-prefix", reason: "it sets \(name) for the command")
            }
            rest.removeFirst()
        }
        if rest.first?.isFlag == true {
            return .ask(rule: "bash:ask:unmatched", reason: "env with options isn't on HQ's list")
        }
        return rest.isEmpty ? Self.allowed : nil
    }
}

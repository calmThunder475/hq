import Foundation

extension BashClassifier {
    /// Git subcommands that only touch the worktree and its repository.
    static let localGit: Set = [
        "status", "diff", "add", "commit", "log", "show", "rev-parse", "symbolic-ref", "ls-files", "ls-tree",
        "blame", "describe", "merge-base", "shortlog", "reflog", "grep", "cat-file", "branch", "checkout", "switch",
        "restore", "stash", "tag", "rm", "mv", "reset", "clean", "cherry-pick", "revert", "show-ref", "name-rev",
        "diff-tree", "for-each-ref", "count-objects", "range-diff", "format-patch", "apply", "notes", "version",
    ]
    static let remoteChanges: Set = ["add", "set-url", "rename", "remove", "rm", "set-head", "set-branches", "prune"]
    static let networkGit: Set = ["fetch", "pull", "clone", "ls-remote", "submodule", "remote-https", "send-email"]
    /// Config keys that would let a later command run code or reach a remote.
    static let guardedGitKeys = [
        "alias.", "remote.", "url.", "core.hookspath", "core.sshcommand", "core.fsmonitor", "credential.",
        "include.", "includeif.", "core.pager", "core.editor", "sequence.editor", "diff.external", "filter.",
    ]

    /// What git's global options (before the subcommand) did: the folder it runs in, and whether a setting is
    /// overridden for the command (`-c`, `--exec-path`).
    struct GitPrefix {
        var walk: Walk
        var overridesConfig = false
        var verdict: Verdict?
    }

    func gitPrefix(_ rest: inout ArraySlice<Arg>, walk: Walk) -> GitPrefix {
        var prefix = GitPrefix(walk: walk)
        while let option = rest.first, option.isFlag || option.dynamic {
            rest.removeFirst()
            let text = option.text
            if text == "-C" || text == "--git-dir" || text == "--work-tree" {
                guard let folder = rest.first else { break }
                rest.removeFirst()
                if let found = check(folder, .read, walk: prefix.walk) { prefix.verdict = found }
                if text == "-C" {
                    prefix.walk.cwd =
                        folder.dynamic
                        ? nil : scope.resolve(folder.text, cwd: prefix.walk.cwd ?? scope.worktree.path)
                }
            } else if text == "-c" || text == "--config-env" || text == "--namespace" {
                if !rest.isEmpty { rest.removeFirst() }
                prefix.overridesConfig = prefix.overridesConfig || text != "--namespace"
            } else if text.hasPrefix("--exec-path") || text.hasPrefix("--config-env=") {
                prefix.overridesConfig = true
            } else if text.hasPrefix("--git-dir=") || text.hasPrefix("--work-tree=") {
                if let found = check(option, .read, walk: prefix.walk) { prefix.verdict = found }
            }
        }
        return prefix
    }

    func git(_ args: ArraySlice<Arg>, walk: inout Walk) -> Verdict {
        var rest = args
        let prefix = gitPrefix(&rest, walk: walk)
        let gitWalk = prefix.walk
        let overridesConfig = prefix.overridesConfig
        guard let sub = rest.first?.text else { return Self.allowed }
        let operands = rest.dropFirst()
        if sub != "push", let verdict = prefix.verdict { return verdict }
        if sub != "push", overridesConfig {
            return .ask(rule: "bash:ask:git-config", reason: "git -c changes git's settings for the command")
        }
        switch sub {
        case "push":
            return .deny(rule: "bash:deny:git-push", denial: .outright("git push"))
        case "remote":
            return operands.contains(where: { Self.remoteChanges.contains($0.text) })
                ? .deny(rule: "bash:deny:git-remote", denial: .outright("Changing git remotes")) : Self.allowed
        case "config": return gitConfig(operands)
        case "rebase", "merge": return integrate(sub, operands)
        default:
            if Self.networkGit.contains(sub) {
                return .ask(rule: "bash:ask:network", reason: "git \(sub) reaches another repository")
            }
            guard Self.localGit.contains(sub) else {
                return .ask(rule: "bash:ask:unmatched", reason: "git \(sub) isn't on HQ's list")
            }
            return readChecks(operands, walk: gitWalk)
        }
    }

    /// `git merge` or `git rebase` of the goal branch (what HQ asks for after a conflict), or continuing one,
    /// is allowed; any other branch asks.
    func integrate(_ sub: String, _ operands: ArraySlice<Arg>) -> Verdict {
        let control: Set = ["--continue", "--abort", "--skip", "--quit"]
        if operands.allSatisfy({ control.contains($0.text) }), !operands.isEmpty { return Self.allowed }
        if let branch = scope.variables["HQ_GOAL_BRANCH"], operands.filter({ !$0.isFlag }).map(\.text) == [branch] {
            return Self.allowed
        }
        return .ask(rule: "bash:ask:git-\(sub)", reason: "git \(sub) of a branch other than the goal branch")
    }

    func gitConfig(_ operands: ArraySlice<Arg>) -> Verdict {
        if operands.contains(where: { ["--global", "--system", "--file", "-f"].contains($0.text) }) {
            return .deny(rule: "bash:deny:git-config", denial: .outright("git config outside the repository"))
        }
        let reads: Set = ["--get", "--get-all", "--get-regexp", "--list", "-l", "--show-origin", "--name-only"]
        let values = operands.filter { !$0.isFlag }
        if operands.contains(where: { reads.contains($0.text) }) || values.count <= 1 { return Self.allowed }
        let key = values.first?.text.lowercased() ?? ""
        if Self.guardedGitKeys.contains(where: { key.hasPrefix($0) }) {
            return .deny(rule: "bash:deny:git-config", denial: .outright("Changing git aliases, remotes or hooks"))
        }
        return .ask(rule: "bash:ask:git-config", reason: "it changes the repository's git settings")
    }

    /// `gh` that only reads goes to the Inbox (it needs the network); anything that changes GitHub is refused.
    func gh(_ args: ArraySlice<Arg>) -> Verdict {
        let words = args.filter { !$0.isFlag }.map(\.text)
        let reads: [[String]] = [
            ["pr", "view"], ["pr", "list"], ["pr", "status"], ["pr", "diff"], ["pr", "checks"], ["issue", "view"],
            ["issue", "list"], ["issue", "status"], ["repo", "view"], ["run", "view"], ["run", "list"],
            ["auth", "status"], ["release", "list"], ["release", "view"],
        ]
        if words.isEmpty || args.contains(where: { $0.text == "--version" })
            || reads.contains(where: { Array(words.prefix(2)) == $0 })
        {
            return .ask(rule: "bash:ask:network", reason: "gh reaches GitHub")
        }
        return .deny(rule: "bash:deny:gh-write", denial: .outright("gh commands that change GitHub"))
    }
}

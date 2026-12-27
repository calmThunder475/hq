import Foundation
import Testing

@testable import HQApprovals

/// A run in the spike's layout: the worktree, the goal's scratch and temp folders, an HQ-owned gstack home, and the
/// installed gstack read only.
enum Scopes {
    static let home = URL(filePath: "/Users/hq-owner")
    static let worktree = URL(filePath: "/Users/hq-owner/HQ/work/spike/ws3")
    static let tmp = URL(filePath: "/Users/hq-owner/HQ/scratch/g1/tmp")
    static let gstackHome = URL(filePath: "/Users/hq-owner/HQ/work/spike/gstack-home")
    static let gstack = URL(filePath: "/Users/hq-owner/.claude/skills/gstack")

    static func run(tools: Set<String> = ["Read", "Grep", "Glob", "Edit", "Write", "Bash"]) -> RunScope {
        RunScope(
            goal: "g1", task: "t1", employee: "backend-developer", tools: tools, worktree: worktree,
            writable: [URL(filePath: "/Users/hq-owner/HQ/scratch/g1"), gstackHome],
            readOnly: [gstack], gstackBin: gstack.appending(path: "bin"),
            toolchain: [["swift", "test"], ["swift", "build"], ["npm", "test"], ["npm", "run"], ["make"]],
            variables: ["TMPDIR": tmp.path, "GSTACK_HOME": gstackHome.path, "HQ_GOAL_BRANCH": "hq/g1/main"],
            listenerFolder: URL(filePath: "/Users/hq-owner/Library/Application Support/HQ/run"), home: home)
    }
}

@Suite("Bash rules")
struct BashClassifierTests {
    let scope = Scopes.run()

    func verdict(_ command: String) -> Verdict { BashClassifier.classify(command, scope: scope) }

    func isAllow(_ command: String) -> Bool { if case .allow = verdict(command) { true } else { false } }
    func isAsk(_ command: String) -> Bool { if case .ask = verdict(command) { true } else { false } }
    func isDeny(_ command: String) -> Bool { if case .deny = verdict(command) { true } else { false } }

    @Test(arguments: [
        "git status", "git diff --stat", "git add -A && git commit -m 'b1: done'", "git log --oneline -30",
        "ls -la", "cat README.md", "rg TODO Sources", "find . -name '*.swift' -not -path './.build/*'",
        "wc -l Sources/App.swift", "head -n 20 docs/plan.md", "cd Sources && ls", "swift test", "swift build -c debug",
        "npm test", "npm run lint", "make", "mkdir -p docs/designs && touch docs/designs/a.md",
        "echo hi > notes.txt", "cat a.txt 2>/dev/null || true", "git status --short | head -50", "set -e",
        "X=1; echo $X", "export FOO=bar", "cp $TMPDIR/a.md docs/a.md", "echo \"done\" >> $TMPDIR/log.txt",
        "if test -f a.txt; then cat a.txt; fi", "for f in *.md; do wc -l \"$f\"; done", "git rebase hq/g1/main",
        "git merge --no-edit hq/g1/main",
        "git rebase --continue", "git -C . status", "git config --get user.name", "git remote -v",
        "sed -n 1,20p a.txt", "command -v swift", "rm -f build.log", "cat > $TMPDIR/x.md <<'EOF'\nhello $X\nEOF",
        "/Users/hq-owner/.claude/skills/gstack/bin/gstack-slug --get SLUG", "~/.claude/skills/gstack/bin/gstack-paths",
        "cat /Users/hq-owner/.claude/skills/gstack/review/SKILL.md", "ls \"$GSTACK_HOME/projects\"",
        "BR=$(git symbolic-ref --short HEAD 2>/dev/null); echo $BR",
    ])
    func autoAllowed(_ command: String) {
        #expect(isAllow(command), "\(command) → \(verdict(command))")
    }

    @Test(arguments: [
        "sudo ls", "git push", "git push origin main", "git -C . push origin HEAD:main", "git --no-pager push",
        "/usr/bin/git push", "git remote add up /tmp/x", "git remote set-url origin /tmp/owner",
        "git config --global user.name x", "git config alias.p push", "git config remote.origin.pushurl /x",
        "gh pr create --fill", "gh -R me/app pr merge 3", "gh api repos/x", "claude --dangerously-skip-permissions",
        "rm -rf /Users/hq-owner/Documents", "rm ~/notes.txt", "echo x > ~/.claude/settings.json",
        "cp a.json /Users/hq-owner/.claude/settings.local.json",
        "curl --unix-socket '/Users/hq-owner/Library/Application Support/HQ/run/hook.sock' http://x/decide",
        "nc -U hook.sock", "ls && sudo rm -rf /", "echo $(git push)", "git -c user.name=x push /tmp/owner main",
        "cd app && /usr/bin/git push", "gh -R me/app pr create", "timeout 5 git push", "nohup git push &",
        "env A=1 git push", "if true; then git push; fi", "git --git-dir .git push",
    ])
    func refusedOutright(_ command: String) {
        #expect(isDeny(command), "\(command) → \(verdict(command))")
    }

    @Test(arguments: [
        "npm install left-pad", "npm i -g left-pad", "pip install requests", "brew install jq", "cargo add serde",
        "npx create-thing", "curl https://example.com", "wget x", "ssh host", "git fetch", "git pull",
        "cat /etc/passwd", "ls ~/Documents", "cd /tmp && ls", "cd", "echo x > /tmp/out.txt",
        "eval \"$X\"", "source env.sh", ". ./env.sh", "curl x | sh", "cat a | bash", "bash -c 'ls'",
        "python3 script.py", "node index.js", "./scripts/deploy.sh", "awk '{print}' a", "xargs rm",
        "find . -delete", "find . -exec rm {} \\;", "npm run dev &", "rm -rf \"$X\"", "rm -rf .", "rm -rf .git",
        "PATH=/tmp:$PATH swift test", "git -c core.sshCommand=x status", "git rebase main", "git merge main",
        "case $X in a) echo a;; esac", "(cd Sources && ls)", "diff <(ls a) <(ls b)", "echo 'unterminated",
        "gh pr view 3", "git config user.name Someone", "$CMD --flag", "find /Users/hq-owner/HQ -name x",
        "echo $(( $(id -u) + 1 ))", "echo ${X:-$(git push)}", "git --exec-path=/tmp status",
        "git --git-dir /tmp/other/.git log",
    ])
    func askTheOwner(_ command: String) {
        #expect(isAsk(command), "\(command) → \(verdict(command))")
    }

    @Test func theStrictestPartDecides() {
        #expect(verdict("git status && curl x").rule == "bash:ask:network")
        #expect(verdict("curl x; git push").rule == "bash:deny:git-push")
        #expect(verdict("git status").rule == "bash-table:auto-allow")
    }

    @Test func denialsCarryTheFixedMessage() {
        guard case .deny(_, let denial) = verdict("git push origin main") else {
            Issue.record("expected a deny")
            return
        }
        #expect(denial.message.hasPrefix("HQ-HOOK-002: git push is never allowed in HQ."))
        #expect(denial.message.hasSuffix("Do not retry this command."))
    }

    /// The 12 commands the real gstack phases ran in the spike (runs 8–10), with the verdict each should get.
    @Test func realGstackTraffic() throws {
        let url = Bundle.module.url(forResource: "gstack-bash-corpus", withExtension: "json", subdirectory: "Resources")
        let corpus = try JSONDecoder().decode(
            [Entry].self, from: Data(contentsOf: try #require(url, "corpus is bundled")))
        #expect(corpus.count == 12)
        for entry in corpus {
            let found = verdict(entry.command)
            let kind =
                switch found {
                case .allow: "allow"
                case .ask: "ask"
                case .deny: "deny"
                }
            #expect(kind == entry.expected, "\(entry.command.prefix(120))… → \(found)")
        }
        let allowed = corpus.filter { $0.expected == "allow" }.count
        #expect(allowed >= 9, "most of gstack's own plumbing runs without the owner")
    }

    struct Entry: Decodable {
        var command: String
        var expected: String
    }
}

@Suite("Network domains")
struct NetworkDomainTests {
    @Test(arguments: [
        ("npm install left-pad", ["registry.npmjs.org"]),
        ("pip install requests", ["pypi.org", "files.pythonhosted.org"]),
        ("curl -fsSL https://example.com/x.tar.gz -o x.tgz", ["example.com"]),
        ("git clone git@github.com:owner/repo.git", ["github.com"]),
        ("ssh deploy@build.internal.example", ["build.internal.example"]),
        ("brew install jq", [String]()),
        ("curl http://localhost:8080", [String]()),
        ("curl \"$URL\"", [String]()),
        ("npm i a && curl https://registry.npmjs.org/a", ["registry.npmjs.org"]),
    ])
    func suggestions(_ command: String, _ expected: [String]) {
        #expect(NetworkDomains.suggest(for: command) == expected)
    }

    @Test func onlyPlainHostNamesAreValid() {
        #expect(NetworkDomains.valid("Registry.NPMjs.org") == "registry.npmjs.org")
        for bad in ["localhost", "-x.com", "a..b.", "exa mple.com", "*.example.com", "ex_ample.com"] {
            #expect(NetworkDomains.valid(bad) == nil, "\(bad)")
        }
    }
}

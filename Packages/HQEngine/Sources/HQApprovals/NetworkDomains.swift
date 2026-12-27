import Foundation

/// The domains a held network call would need, offered on its Inbox card as "Allow network: <domain> for this
/// run" (plan, M3 "Per-run network grants"). Only these can be granted: the owner picks from the list, never
/// types a domain.
public enum NetworkDomains {
    /// The registries each package manager reaches. Global installers (brew, apt, port, mas) have none: they
    /// change the Mac, not the worktree, so they are never a per-run network grant.
    static let registries: [String: [String]] = [
        "npm": ["registry.npmjs.org"], "npx": ["registry.npmjs.org"], "pnpm": ["registry.npmjs.org"],
        "yarn": ["registry.yarnpkg.com", "registry.npmjs.org"], "bun": ["registry.npmjs.org"],
        "bunx": ["registry.npmjs.org"], "pip": ["pypi.org", "files.pythonhosted.org"],
        "pip3": ["pypi.org", "files.pythonhosted.org"], "uv": ["pypi.org", "files.pythonhosted.org"],
        "poetry": ["pypi.org", "files.pythonhosted.org"], "cargo": ["index.crates.io", "static.crates.io"],
        "gem": ["rubygems.org"], "go": ["proxy.golang.org", "sum.golang.org"], "composer": ["repo.packagist.org"],
    ]

    public static func suggest(for command: String) -> [String] {
        guard let script = try? ShellLexer.parse(command) else { return [] }
        var found: [String] = []
        for simple in script.commands {
            let words = simple.words.compactMap(\.plain)
            guard let base = words.first.map({ ($0 as NSString).lastPathComponent }) else { continue }
            found += registries[base] ?? []
            found += words.dropFirst().compactMap(host)
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0).inserted }
    }

    /// The host of a URL (`https://host/...`), an scp-style git remote (`git@host:repo`) or an ssh target
    /// (`user@host`); nil for anything else.
    static func host(_ word: String) -> String? {
        if let url = URL(string: word), let scheme = url.scheme, ["http", "https", "git", "ssh"].contains(scheme) {
            return url.host().flatMap(valid)
        }
        guard let sign = word.firstIndex(of: "@"), !word.hasPrefix("-") else { return nil }
        let rest = word[word.index(after: sign)...]
        return valid(String(rest.prefix { $0 != ":" && $0 != "/" }))
    }

    /// A lower-case DNS name with at least one dot: letters, digits, hyphens and dots only.
    public static func valid(_ host: String) -> String? {
        let host = host.lowercased()
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."), !host.hasPrefix("-"),
            host.unicodeScalars.allSatisfy(allowed.contains), host.count <= 253
        else { return nil }
        return host
    }
}

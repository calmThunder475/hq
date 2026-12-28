import Foundation

/// The files in the owner's projects that HQ never copies, reads or sends (owner change 23): secrets, build folders and
/// caches, and anything very big. One list, used by the copy, by the hook and by everything HQ writes about a project.
public struct LeftOut: Sendable, Equatable, Codable {
    public enum Why: String, Sendable, Codable, CaseIterable {
        case secret, build, big

        /// For the owner's Inbox: why HQ left the file out.
        public var words: String {
            switch self {
            case .secret: "it looks like a file with keys or passwords"
            case .build: "it is in a build or cache folder"
            case .big: "it is larger than 50 MB"
            }
        }
    }

    public static let largest: Int64 = 50 * 1024 * 1024

    /// The lines of the project's own `.gitignore` that name secrets.
    public var ownPatterns: [String]

    public init(ownPatterns: [String] = []) { self.ownPatterns = ownPatterns }

    public init(gitignore: String) {
        ownPatterns = gitignore.split(whereSeparator: \.isNewline).compactMap { line in
            var pattern = line.trimmingCharacters(in: .whitespaces)
            guard !pattern.isEmpty, !pattern.hasPrefix("#"), !pattern.hasPrefix("!") else { return nil }
            let lower = pattern.lowercased()
            guard Self.secretWords.contains(where: lower.contains) else { return nil }
            while pattern.hasPrefix("/") || pattern.hasPrefix("**/") {
                pattern = String(pattern.dropFirst(pattern.hasPrefix("/") ? 1 : 3))
            }
            while pattern.hasSuffix("/") || pattern.hasSuffix("/*") {
                pattern = String(pattern.dropLast(pattern.hasSuffix("/") ? 1 : 2))
            }
            return pattern.isEmpty || pattern.allSatisfy({ "*./".contains($0) }) ? nil : pattern.lowercased()
        }
    }

    static let secretWords = [
        "secret", "credential", "password", "passwd", "token", "private", "cert", "keychain", "keystore", ".env",
        ".key", ".pem", ".p12", ".pfx", ".p8", "apikey", "api_key", "api-key", "auth", "id_rsa", "id_ed25519",
    ]

    /// Shell patterns, lower case, matched against every part of a path.
    static let secrets = [
        ".env", ".env.*", ".envrc", "*.env", "*.pem", "*.p12", "*.pfx", "*.p8", "*.key", "*.ppk", "*.cer", "*.crt",
        "*.der", "*.jks", "*.keystore", "*.kdbx", "*.mobileprovision", "*.provisionprofile", "id_*", ".npmrc", ".netrc",
        "_netrc", ".pypirc", ".git-credentials", ".htpasswd", "*.keychain*", "credentials*", ".credentials*",
        "secrets*", ".secrets*", "secret.*", "passwords*", "password.*", "passwd", ".ssh", ".gnupg", ".aws",
        "service-account*.json", "serviceaccount*.json",
    ]
    /// Shared on purpose: they say which settings exist, without their values.
    static let templates: Set = [".env.example", ".env.sample", ".env.template", ".env.dist", ".env.defaults"]

    /// Spelled as the tools spell them, so a source folder named `Build` is still read.
    static let buildFolders: Set = [
        "node_modules", ".build", "build", "dist", "target", "DerivedData", ".next", ".nuxt", ".cache",
        "__pycache__", ".pytest_cache", ".mypy_cache", ".venv", "venv", "Pods", ".gradle", ".swiftpm", ".turbo",
        ".parcel-cache", "bower_components", ".terraform", "Carthage",
    ]

    /// Why a file is left out, by its path inside the project; nil when HQ may copy it.
    public func why(_ path: String, bytes: Int64 = 0) -> Why? {
        let parts = path.split(separator: "/").map(String.init)
        guard let name = parts.last else { return nil }
        if isSecret(path) { return .secret }
        if parts.dropLast().contains(where: Self.buildFolders.contains) || name == "node_modules" { return .build }
        return bytes > Self.largest ? .big : nil
    }

    /// True for a folder HQ doesn't look into at all.
    public func skipsFolder(_ path: String) -> Bool {
        guard let name = path.split(separator: "/").last.map(String.init) else { return false }
        return name == ".git" || Self.buildFolders.contains(name) || isSecret(path)
    }

    public func isSecret(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map { $0.lowercased() }
        for part in parts where !Self.templates.contains(part) {
            if part == ".git" || Self.secrets.contains(where: { Self.matches($0, part) }) { return true }
        }
        guard let name = parts.last, !Self.templates.contains(name) else { return false }
        let whole = parts.joined(separator: "/")
        return ownPatterns.contains { pattern in
            pattern.contains("/")
                ? Self.matches(pattern, whole) || Self.matches(pattern + "/*", whole)
                : parts.contains { Self.matches(pattern, $0) }
        }
    }

    static func matches(_ pattern: String, _ text: String) -> Bool { fnmatch(pattern, text, 0) == 0 }

    /// The file in a shell word that HQ leaves out, if the word names one: `HEAD:.env`, `--file=secrets.json`.
    /// A plain word such as `credentials` is not a file; one with a dot or a slash is.
    public func secret(inWord word: String) -> String? {
        word.split(whereSeparator: { ":=,;@".contains($0) || $0.isWhitespace }).map(String.init).first { piece in
            let shaped = piece.contains("/") || piece.contains(".") || piece.lowercased().hasPrefix("id_rsa")
            return shaped && isSecret(piece)
        }
    }
}

/// What HQ may do in a folder the owner granted (owner change 23). Nothing is granted until the owner picks the folder.
public enum ProjectAccess: String, Sendable, Codable, CaseIterable {
    /// Employees read HQ's own copy, and nothing goes back.
    case readOnly = "read_only"
    /// Employees change HQ's own copy, and the owner's Merge brings it back.
    case work

    public func title(_ kind: WorkspaceKind) -> String {
        switch self {
        case .readOnly: "Read only"
        case .work: kind == .folder ? "Work in a copy" : "Work on a branch"
        }
    }

    public func words(_ kind: WorkspaceKind) -> String {
        switch self {
        case .readOnly: "Employees read it. Nothing in the folder ever changes."
        case .work:
            kind == .folder
                ? "Employees work in HQ's own copy. The folder changes only when you click Merge."
                : "Employees work on HQ's own branches. The folder changes only when you click Merge."
        }
    }
}

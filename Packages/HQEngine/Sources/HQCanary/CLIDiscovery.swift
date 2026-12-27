import Foundation
import HQGit
import HQModel

/// Finds the `claude` CLI. A GUI app gets a minimal PATH, so HQ asks the owner's login shell first
/// (`command -v claude`), then tries the known install paths. A Settings override wins (plan, M3 "Finding the CLI").
public enum CLIDiscovery {
    public static func knownPaths(home: URL) -> [URL] {
        [
            home.appending(path: ".local/bin/claude"), URL(filePath: "/opt/homebrew/bin/claude"),
            URL(filePath: "/usr/local/bin/claude"), home.appending(path: ".npm-global/bin/claude"),
            home.appending(path: ".claude/local/claude"),
        ]
    }

    /// The first executable of: the override, the login shell's answer, the known paths.
    public static func locate(
        override: URL?, home: URL, loginShell: () -> String? = { loginShellLookup() }
    ) -> URL? {
        if let override { return isExecutable(override) ? override : nil }
        if let found = loginShell().map({ URL(filePath: $0) }), isExecutable(found) { return found }
        return knownPaths(home: home).first(where: isExecutable)
    }

    /// The folders where the other brains' programs usually are.
    public static func usualFolders(home: URL) -> [URL] {
        ["/opt/homebrew/bin", "/usr/local/bin", home.path + "/.local/bin", home.path + "/.npm-global/bin"]
            .map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// Where Codex or Gemini is, by looking only: nothing is run before the owner turned it on.
    public static func other(_ command: String, in folders: [URL]) -> URL? {
        folders.map { $0.appending(path: command) }.first(where: isExecutable)
    }

    static func isExecutable(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: url.path)
    }

    /// Runs the owner's login shell once, only to print where `claude` is; nil on any failure or after 5 s.
    public static func loginShellLookup(shell: String? = ProcessInfo.processInfo.environment["SHELL"]) -> String? {
        let shell = shell.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? "/bin/zsh"
        let output = Command.run(shell, ["-lc", "command -v claude"], timeout: 5)
        let line = output?.split(separator: "\n").last.map(String.init)?.trimmingCharacters(in: .whitespaces)
        return line.flatMap { $0.hasPrefix("/") ? $0 : nil }
    }

    /// `claude --version` prints `2.1.353 (Claude Code)`.
    public static func version(of cli: URL) -> String? {
        Command.run(cli.path, ["--version"], timeout: 10).flatMap(parseVersion)
    }

    public static func parseVersion(_ text: String) -> String? {
        text.split(whereSeparator: \.isWhitespace).map(String.init).first { word in
            let parts = word.split(separator: ".")
            return parts.count == 3 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        }
    }
}

/// The CLI versions HQ has recorded stream fixtures for (`Tests/Fixtures/claude-<version>/`). Any other version
/// runs the canary before new starts.
public enum FixtureCatalog {
    public static let recorded: Set<String> = ["2.1.353"]

    public static func needsCanary(_ version: String) -> Bool { !recorded.contains(version) }
}

/// A short subprocess with a deadline: stdout only, stdin from /dev/null (or a file), nothing inherited but a small
/// environment.
public enum Command {
    /// The command's stdout, or nil when it fails or runs past 10 s.
    public static func output(_ executable: String, _ arguments: [String]) -> String? {
        run(executable, arguments, timeout: 10)
    }

    /// The same with its own time limit and folder.
    public static func run(
        _ executable: String, _ arguments: [String], timeout: TimeInterval, input: URL? = nil, directory: URL? = nil
    ) -> String? {
        let environment = ProcessInfo.processInfo.environment
            .filter { ["HOME", "USER", "LOGNAME", "PATH", "LANG"].contains($0.key) }
        // Never `Process`: its helper threads can starve while every thread waits for git.
        let result = try? Subprocess.run(
            URL(filePath: executable), arguments: arguments, environment: environment, directory: directory,
            input: input, timeout: timeout)
        guard let result, result.status == 0 else { return nil }
        return String(bytes: result.stdout, encoding: .utf8)
    }
}

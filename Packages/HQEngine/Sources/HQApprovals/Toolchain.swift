import Foundation

/// The project's own build, test, lint and format commands, found from the files in its worktree. They are
/// auto-allowed as word prefixes; they still run inside the Bash sandbox, so a project script can't write outside
/// the workspace or reach the network.
public enum Toolchain {
    static let markers: [(file: String, commands: [[String]])] = [
        ("Package.swift", [["swift", "build"], ["swift", "test"], ["swift", "run"]]),
        ("package.json", [["npm", "test"], ["npm", "run"], ["npm", "t"], ["yarn", "test"], ["yarn", "run"]]),
        ("Makefile", [["make"]]),
        ("pyproject.toml", [["pytest"], ["python3", "-m", "pytest"], ["ruff"], ["black"]]),
        ("setup.py", [["pytest"], ["python3", "-m", "pytest"]]),
        ("pytest.ini", [["pytest"], ["python3", "-m", "pytest"]]),
        ("Cargo.toml", [["cargo", "build"], ["cargo", "test"], ["cargo", "fmt"], ["cargo", "clippy"]]),
        ("go.mod", [["go", "build"], ["go", "test"], ["go", "vet"], ["gofmt"]]),
        (".swiftlint.yml", [["swiftlint"]]),
        (".swift-format", [["swift-format"], ["xcrun", "swift-format"]]),
    ]

    public static func detect(in worktree: URL) -> [[String]] {
        var found: [[String]] = []
        for marker in markers where FileManager.default.fileExists(atPath: worktree.appending(path: marker.file).path) {
            for command in marker.commands where !found.contains(command) { found.append(command) }
        }
        return found
    }
}

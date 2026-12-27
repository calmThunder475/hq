import Foundation
import HQAdapters
import HQGit
import HQModel
import Synchronization

/// Codex or Gemini on this Mac (owner change 19): its version, whether it is signed in, its own sign-in and sign-out.
///
/// HQ never sees, types or stores a password or a token. The program opens its provider's page in the owner's browser and
/// keeps its login where it always does; what it prints while signing in is thrown away, or read only for yes or no.
public struct BrainTool: Sendable {
    public enum SignIn: Sendable, Equatable {
        case yes, none
        /// Signed in with a key that is paid for by use. HQ never spends money, so it doesn't run on one.
        case paidKey
    }

    public let brain: Brain
    public let executable: URL
    /// Starts the program: the owner's home and login shell path, and never a key of theirs.
    public let environment: [String: String]
    /// An empty folder of HQ's to start it in.
    public let folder: URL
    public var clock: any EngineClock = SystemClock()
    /// The provider's page gives up after about this long as well.
    public var signInLimit = Duration.seconds(600)

    public init(brain: Brain, executable: URL, environment: [String: String], folder: URL) {
        (self.brain, self.executable, self.environment, self.folder) = (brain, executable, environment, folder)
    }

    /// The same few variables every CLI gets, and the folders its program and Node are in.
    public static func environment(from own: [String: String], executable: URL, home: URL) -> [String: String] {
        var environment = ClaudeCodeAdapter.baseEnvironment(from: own, path: nil)
        environment["HOME"] = home.path
        // Google's work accounts name their project this way; it isn't a secret.
        environment["GOOGLE_CLOUD_PROJECT"] = own["GOOGLE_CLOUD_PROJECT"]
        let folders = [executable.deletingLastPathComponent().path] + CLIDiscovery.usualFolders(home: home).map(\.path)
        environment["PATH"] = (folders + (own["PATH"] ?? "/usr/bin:/bin").split(separator: ":").map(String.init))
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ":")
        return environment
    }

    public var version: String? { run(["--version"], 15).flatMap { CLIDiscovery.parseVersion($0.output) } }

    public func signedIn() async -> SignIn {
        switch brain {
        case .claudeCode, .local: return .none
        case .codex:
            // The line is read for this alone and never kept: it can name part of a key.
            guard let said = run(["login", "status"], 15), said.status == 0 else { return .none }
            return said.output.contains("Logged in using ChatGPT") ? .yes : .paidKey
        case .gemini:
            // A new session starts without a browser only when Gemini has the owner's Google sign-in. No model is asked.
            let ask = JSONLine.ask(2, "session/new", ["cwd": .string(folder.path), "mcpServers": []])
            return await acp(ask, limit: .seconds(30), extra: ["NO_BROWSER": "true"]) ? .yes : .none
        }
    }

    /// The program's own sign-in, which opens the browser itself. Returns when it is over, however it ended.
    public func signIn() async {
        switch brain {
        case .local: return
        case .claudeCode: _ = try? await process(["auth", "login"], signInLimit).run()
        case .codex: _ = try? await process(["login"], signInLimit).run()
        case .gemini:
            _ = await acp(JSONLine.ask(2, "authenticate", ["methodId": "oauth-personal"]), limit: signInLimit)
        }
    }

    /// Gemini has no sign-out outside its own window, so the owner does that part there.
    public var signsOutByItself: Bool { brain == .codex }

    public func signOut() {
        if brain == .codex { _ = run(["logout"], 15) }
    }

    private func acp(_ question: String, limit: Duration, extra: [String: String] = [:]) async -> Bool {
        let hello = JSONLine.ask(1, "initialize", ["protocolVersion": 1, "clientCapabilities": [:]])
        let answer = Answer()
        var process = process(["--acp"], limit)
        process.environment.merge(extra) { $1 }
        _ = try? await process.run(
            output: { text in
                answer.value.withLock { $0 = JSONLine.answer(2, in: text) }
                return JSONLine.answer(2, in: text) != nil || JSONLine.answer(1, in: text) == false
            }, asking: [hello, question])
        return answer.value.withLock { $0 } == true
    }

    private func process(_ arguments: [String], _ limit: Duration) -> ToolProcess {
        ToolProcess(
            executable: executable, arguments: arguments, environment: environment, directory: folder, limit: limit,
            clock: clock)
    }

    private func run(_ arguments: [String], _ seconds: TimeInterval) -> (status: Int32, output: String)? {
        guard
            let result = try? Subprocess.run(
                executable, arguments: arguments, environment: environment, directory: folder, timeout: seconds)
        else { return nil }
        let text = [result.stdout, result.stderr].compactMap { String(bytes: $0, encoding: .utf8) }
        return (result.status, text.joined(separator: "\n"))
    }
}

private final class Answer: Sendable {
    let value = Mutex<Bool?>(nil)
}

/// Holds Gemini to the owner's Google sign-in: with this in force its CLI refuses to run on an API key, whatever its other
/// settings say.
public enum GeminiAccount {
    public static let variable = "GEMINI_CLI_SYSTEM_SETTINGS_PATH"
    static let settings = #"{"security":{"auth":{"selectedType":"oauth-personal","enforcedType":"oauth-personal"}}}"#

    /// Writes the settings (0600) and returns the variable that names them.
    public static func hold(in folder: URL) throws -> [String: String] {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appending(path: "gemini-account.json")
        try Data(settings.utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return [variable: file.path]
    }
}

/// Installing one of the programs, after the owner saw the command and pressed Install.
public struct BrainInstall: Sendable, Equatable {
    public enum Source: String, Sendable, CaseIterable { case npm, homebrew }

    public let brain: Brain
    public let source: Source

    public init(_ brain: Brain, from source: Source) { (self.brain, self.source) = (brain, source) }

    /// The official package, and exactly what runs.
    public var command: String {
        switch (source, brain) {
        // A person installs a runner for local models themselves.
        case (_, .local): ""
        case (.npm, .claudeCode): "npm install -g @anthropic-ai/claude-code"
        case (.homebrew, .claudeCode): "brew install --cask claude-code"
        case (.npm, .codex): "npm install -g @openai/codex"
        case (.npm, .gemini): "npm install -g @google/gemini-cli"
        case (.homebrew, .codex): "brew install --cask codex"
        case (.homebrew, .gemini): "brew install gemini-cli"
        }
    }

    public var origin: String {
        let maker =
            switch brain {
            case .claudeCode: "Anthropic"
            case .codex: "OpenAI"
            case .gemini, .local: "Google"
            }
        return source == .npm ? "\(maker)'s package on npmjs.com" : "Homebrew's copy of \(maker)'s program"
    }

    var program: String { source == .npm ? "npm" : "brew" }

    /// Where to get what is missing; HQ never installs it.
    public static let nodeLink = URL(string: "https://nodejs.org/en/download")
    public static let brewLink = URL(string: "https://brew.sh")

    public enum Outcome: Sendable, Equatable {
        case done
        /// npm or Homebrew isn't on this Mac.
        case missing(Source)
        case failed(Int32)
        case stopped
    }

    /// Runs the command in the owner's own login shell, never as an administrator. `said` gets everything printed so far.
    public func run(
        shell: URL, environment: [String: String], folder: URL, clock: any EngineClock,
        said: @escaping @Sendable (String) -> Void
    ) async throws -> Outcome {
        let script = "command -v \(program) >/dev/null 2>&1 || exit 127; \(command)"
        let process = ToolProcess(
            executable: shell, arguments: ["-lc", script], environment: environment, directory: folder,
            limit: .seconds(900), clock: clock)
        let ending = try await process.run(output: { text in
            said(text)
            return false
        })
        switch ending {
        case .exited(0): return .done
        case .exited(127): return .missing(source)
        case .exited(let status): return .failed(status)
        case .stopped: return .stopped
        }
    }
}

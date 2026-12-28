import Darwin
import Foundation
import HQAdapters
import HQApprovals
import HQModel

/// Runs a plan's `done_when` commands for HQ's own check (plan, M2 and M3). The commands come from the CEO's
/// plan, so each one goes through the same Bash classifier as an agent's call first: a refused command never runs,
/// and one that would need the owner is left unchecked with its reason. The rest run under `sandbox-exec` with no
/// network, writes only inside the worktree and the goal's scratch folder, the owner's secrets folders and HQ's
/// own data unreadable, a small environment, and a time limit.
public struct SandboxedCommands: CommandRunner {
    public let paths: HQPaths
    public let home: URL
    /// `PATH` for the commands (the login shell's, from the app); toolchains need it.
    public var path = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
    public var timeout: Duration = .seconds(600)
    /// The owner's projects: a check works in HQ's copy and never reads the original.
    public var ownersFolders: @Sendable () -> [URL] = { [] }
    public var clock: any EngineClock = SystemClock()
    /// The most output kept for the Report (the tail).
    static let outputLimit = 64 * 1024

    public init(paths: HQPaths, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.paths = paths
        self.home = home
    }

    /// Home folders no check ever needs to read.
    static let unreadable = [
        ".ssh", ".aws", ".gnupg", ".config/gh", ".netrc", ".docker", ".kube", "Library/Keychains",
        "Library/Application Support/Claude", ".claude",
    ]

    func scope(_ directory: URL, scratch: URL) -> RunScope {
        RunScope(
            goal: "done-when", task: "check", employee: "hq", tools: ["Bash"], worktree: directory,
            writable: [scratch], toolchain: Toolchain.detect(in: directory),
            variables: ["TMPDIR": scratch.path], listenerFolder: paths.run, home: home)
    }

    public func refusal(_ command: String, in directory: URL) -> String? {
        switch BashClassifier.classify(command, scope: scope(directory, scratch: scratchFolder(for: directory))) {
        case .allow: nil
        case .ask(_, let reason): "it would need your approval (\(reason))"
        case .deny(let rule, _): "HQ refuses it (\(rule))"
        }
    }

    func scratchFolder(for directory: URL) -> URL {
        paths.scratch.appending(path: "checks/\(directory.lastPathComponent)", directoryHint: .isDirectory)
    }

    /// The Seatbelt profile: everything a build needs, minus the network, writes outside the run's folders and
    /// reads of secrets and HQ's own data (its database and the listener's folder).
    func profile(worktree: URL, scratch: URL) -> String {
        func quoted(_ path: String) -> String { "\"" + path.replacingOccurrences(of: "\"", with: "") + "\"" }
        func quoted(_ url: URL) -> String { quoted(Self.real(url)) }
        let realHome = Self.real(home)
        let secrets =
            (Self.unreadable.map { "(subpath \(quoted(realHome + "/" + $0)))" }
            + ownersFolders().map { "(subpath \(quoted($0)))" }).joined(separator: " ")
        return """
            (version 1)
            (allow default)
            (deny network*)
            (deny file-read* (require-any \(secrets) (subpath \(quoted(paths.dataRoot)))))
            (deny file-write* (require-not (require-any (subpath \(quoted(worktree))) (subpath \(quoted(scratch)))
                (literal "/dev/null") (literal "/dev/tty") (literal "/dev/stdout") (literal "/dev/stderr"))))
            """
    }

    public func run(_ command: String, in directory: URL) async -> (status: Int32, output: String)? {
        guard refusal(command, in: directory) == nil else { return nil }
        return await execute(command, in: directory)
    }

    /// Runs a command in the sandbox without asking the classifier (tests use it to prove the sandbox itself).
    func execute(_ command: String, in directory: URL) async -> (status: Int32, output: String) {
        let scratch = scratchFolder(for: directory)
        let tmp = scratch.appending(path: "tmp", directoryHint: .isDirectory)
        // Made before the profile, so its real path can be resolved.
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let log = scratch.appending(path: "check-\(UUID().uuidString.prefix(8)).log")
        let environment = [
            "HOME": home.path, "PATH": path, "TMPDIR": tmp.path, "LANG": "en_US.UTF-8", "TERM": "dumb", "CI": "1",
        ]
        let identity: ProcessIdentity
        do {
            identity = try ProcessGroup.spawn(
                "/usr/bin/sandbox-exec",
                arguments: ["-p", profile(worktree: directory, scratch: scratch), "/bin/zsh", "-f", "-c", command],
                directory: directory, output: log, environment: environment)
        } catch {
            return (127, "HQ couldn't start the check: \(error)")
        }
        let clock = clock
        let timeout = timeout
        let watchdog = Task.detached {
            try await clock.sleep(for: timeout)
            _ = await ProcessGroup.stop(identity, grace: .seconds(2), clock: clock)
        }
        // On a thread of its own: waiting on one of Swift's few would keep the watchdog from its turn on a busy Mac.
        let status = await withCheckedContinuation { done in
            Thread { done.resume(returning: Self.wait(identity.pid)) }.start()
        }
        watchdog.cancel()
        let output = Self.tail(of: log, bytes: Self.outputLimit)
        try? FileManager.default.removeItem(at: log)
        return (status, output)
    }

    /// The kernel's spelling of a path (`/private/var/…`), which Seatbelt matches against. Foundation's
    /// `resolvingSymlinksInPath` drops `/private`, so it can't be used here. A missing path keeps its own spelling.
    static func real(_ url: URL) -> String {
        guard let resolved = realpath(url.path, nil) else { return url.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The last `bytes` of a file, never reading more; a cut starts at the next full line.
    static func tail(of url: URL, bytes: Int) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        try? handle.seek(toOffset: start)
        var data = (try? handle.readToEnd()) ?? Data()
        if start > 0, let newline = data.firstIndex(of: UInt8(ascii: "\n")) { data = data[(newline + 1)...] }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    /// The exit status, or 128 + the signal that ended it.
    static func wait(_ pid: pid_t) -> Int32 {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0, errno == EINTR {}
        let low = status & 0x7f
        return low == 0 ? (status >> 8) & 0xff : 128 + low
    }
}

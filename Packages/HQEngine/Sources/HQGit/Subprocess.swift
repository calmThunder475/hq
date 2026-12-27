import Darwin
import Foundation
import HQModel

/// The result of a finished child process.
public struct SubprocessResult: Sendable, Equatable {
    /// The exit code, or 128 + the signal number if it was killed.
    public var status: Int32
    public var stdout: Data
    public var stderr: Data
}

/// Runs a short command to completion with `posix_spawn` and `waitpid`.
///
/// Why not `Process`: reading its pipes needs helper threads, and from Swift concurrency's cooperative pool a
/// blocked wait on dispatch work can starve (seen in HQGitTests: every pool thread waited on a stderr reader that
/// never got a thread). Here output goes to private temporary files (0600, removed after reading), the wait is a
/// plain `waitpid`, and `POSIX_SPAWN_CLOEXEC_DEFAULT` keeps every other descriptor out of the child, so a
/// background process the command starts can't hold HQ's output open.
public enum Subprocess {
    /// With a `timeout`, a child that runs past it is stopped and `POSIXError(.ETIMEDOUT)` is thrown.
    public static func run(
        _ executable: URL, arguments: [String], environment: [String: String], directory: URL? = nil,
        input: URL? = nil, timeout: TimeInterval? = nil
    ) throws -> SubprocessResult {
        let scratch = FileManager.default.temporaryDirectory
        let outURL = scratch.appending(path: "hq-out-\(UUID().uuidString)")
        let errURL = scratch.appending(path: "hq-err-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: outURL)
            try? FileManager.default.removeItem(at: errURL)
        }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, input?.path ?? "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, outURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        posix_spawn_file_actions_addopen(&actions, 2, errURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        if let directory { posix_spawn_file_actions_addchdir(&actions, directory.path) }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | ChildSignals.reset(&attributes)))

        let argv = ([executable.path] + arguments).map { strdup($0) } + [nil]
        let envp = ChildEnvironment.clean(environment).map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, executable.path, &actions, &attributes, argv, envp)
        guard spawned == 0 else { throw POSIXError(POSIXErrorCode(rawValue: spawned) ?? .EIO) }
        let status = try wait(for: pid, atMost: timeout)
        let signal = status & 0x7f
        return SubprocessResult(
            status: signal == 0 ? (status >> 8) & 0xff : 128 + signal,
            stdout: (try? Data(contentsOf: outURL)) ?? Data(), stderr: (try? Data(contentsOf: errURL)) ?? Data())
    }

    /// Looks every few milliseconds while there is a deadline: no other thread has to run for it to pass.
    private static func wait(for pid: pid_t, atMost timeout: TimeInterval?) throws -> Int32 {
        var status: Int32 = 0, left = timeout, stops = [SIGTERM, SIGKILL][...], isLate = false
        while true {
            let done = waitpid(pid, &status, left == nil ? 0 : WNOHANG)
            if done == pid { break }
            if done == -1, errno != EINTR { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ECHILD) }
            guard done == 0, let now = left else { continue }
            if now > 0 {
                poll(nil, 0, 5)
                left = now - 0.005
            } else {
                isLate = true
                stops.popFirst().map { _ = kill(pid, $0) }
                // A second to end by itself; after SIGKILL the plain wait is short.
                left = stops.isEmpty ? nil : 1
            }
        }
        if isLate { throw POSIXError(.ETIMEDOUT) }
        return status
    }
}

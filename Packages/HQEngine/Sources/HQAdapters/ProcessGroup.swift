import Darwin
import Foundation
import HQModel

/// Who a run's process is: enough to find it again after HQ restarts without mistaking a reused PID for it.
public struct ProcessIdentity: Sendable, Equatable, Codable {
    public var pid: Int32
    public var pgid: Int32
    /// Seconds since 1970 from the kernel's process table.
    public var startTime: Double

    public init(pid: Int32, pgid: Int32, startTime: Double) {
        self.pid = pid
        self.pgid = pgid
        self.startTime = startTime
    }
}

public enum ProcessGroupError: Error, Equatable, CustomStringConvertible {
    case spawnFailed(Int32)
    case noStartTime(Int32)

    public var description: String {
        switch self {
        case .spawnFailed(let code): "HQ-PROC-001: posix_spawn failed (\(String(cString: strerror(code))))"
        case .noStartTime(let pid): "HQ-PROC-002: no process table entry for \(pid)"
        }
    }
}

/// Each run is spawned in its own process group, so stopping it also stops the test runners, dev servers and
/// watchers it started (eng review, "Process groups").
public enum ProcessGroup {
    /// Spawns `executable` as the leader of a new process group. stdin is `input` (the read end of a
    /// pipe) or /dev/null; stdout goes to `pipe` when given (the write end of a pipe), else with stderr to `output` (a
    /// private 0600 file) or /dev/null.
    public static func spawn(
        _ executable: String, arguments: [String], directory: URL? = nil, output: URL? = nil,
        environment: [String: String]? = nil, pipe: Int32? = nil, input: Int32? = nil,
        suspended: Bool = false
    ) throws -> ProcessIdentity {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        if let input {
            posix_spawn_file_actions_adddup2(&actions, input, 0)
        } else {
            posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        }
        let sink = output?.path ?? "/dev/null"
        if let pipe {
            posix_spawn_file_actions_adddup2(&actions, pipe, 1)
            posix_spawn_file_actions_addopen(&actions, 2, sink, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        } else {
            posix_spawn_file_actions_addopen(&actions, 1, sink, O_WRONLY | O_CREAT | O_APPEND, 0o600)
            posix_spawn_file_actions_adddup2(&actions, 1, 2)
        }
        if let directory { posix_spawn_file_actions_addchdir(&actions, directory.path) }
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        // Suspended: the caller records the process (for the listener's group check) before it runs, then
        // sends SIGCONT.
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | (suspended ? POSIX_SPAWN_START_SUSPENDED : 0)
        posix_spawnattr_setflags(&attributes, Int16(flags | ChildSignals.reset(&attributes)))
        posix_spawnattr_setpgroup(&attributes, 0)
        let argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        let envp: [UnsafeMutablePointer<CChar>?] =
            ChildEnvironment.clean(environment ?? ProcessInfo.processInfo.environment).map {
                strdup("\($0.key)=\($0.value)")
            } + [nil]
        defer { envp.forEach { free($0) } }
        var pid: pid_t = 0
        let code = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
        guard code == 0 else { throw ProcessGroupError.spawnFailed(code) }
        // A quick program may have ended already. It stays in the table until its caller waits for it.
        guard let start = startTime(of: pid, orEnded: true) else { throw ProcessGroupError.noStartTime(pid) }
        return ProcessIdentity(pid: pid, pgid: pid, startTime: start)
    }

    /// The process's start time, or nil when there's no such process (or it is a zombie).
    public static func startTime(of pid: Int32) -> Double? { startTime(of: pid, orEnded: false) }

    static func startTime(of pid: Int32, orEnded: Bool) -> Double? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid,
            orEnded || info.kp_proc.p_stat != SZOMB
        else { return nil }
        let time = info.kp_proc.p_un.__p_starttime
        return Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
    }

    /// True only when the PID is alive and is still the process HQ started.
    public static func isAlive(_ identity: ProcessIdentity) -> Bool {
        startTime(of: identity.pid) == identity.startTime
    }

    /// True while any process in the group exists.
    public static func groupExists(_ pgid: Int32) -> Bool { killpg(pgid, 0) == 0 }

    /// SIGINT to the group, SIGTERM after `grace`, SIGKILL after another `grace`; returns once the group is gone
    /// (true) or the last wait ran out (false). It never signals a group whose leader isn't the recorded process.
    @discardableResult
    public static func stop(_ identity: ProcessIdentity, grace: Duration, clock: any EngineClock) async -> Bool {
        // HQ spawns every run as its own group leader, so a stored group that isn't the PID's is not ours.
        guard identity.pgid == identity.pid, identity.pid > 1 else { return false }
        guard isAlive(identity) else { return !groupExists(identity.pgid) }
        for signal in [SIGINT, SIGTERM, SIGKILL] {
            killpg(identity.pgid, signal)
            let deadline = clock.now().addingTimeInterval(grace.timeInterval)
            while clock.now() < deadline {
                if !groupExists(identity.pgid) { return true }
                try? await clock.sleep(for: .milliseconds(50))
            }
            if !groupExists(identity.pgid) { return true }
        }
        return !groupExists(identity.pgid)
    }
}

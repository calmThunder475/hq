import CryptoKit
import Darwin
import Foundation
import HQAdapters
import HQApprovals
import HQHookKit
import HQModel
import Synchronization

/// HQ's hook listener: a private `AF_UNIX` socket (0600, in a 0700 folder) that only the owner's account can
/// open. Nothing listens on the network. Each connection carries one hook event from `hq-hook`; the listener
/// matches it to a live run HQ started (token hash, CLI session id, and the peer's process group), then hands
/// SessionStart and PreToolUse to the gate. It can only observe or ask: no request grants, allows, answers or
/// changes state.
public final class HookListener: HookRegistry {
    /// A run HQ started, as the listener knows it. The token itself is never kept, only its SHA-256.
    public struct Registration: Sendable, Equatable {
        public var goal: String
        public var task: String
        public var sessionID: String
        /// The run's process group, recorded before its process runs; a peer in any other group, or any call
        /// before it is known, is refused.
        public var processGroup: pid_t?
    }

    public enum ListenerError: Error, Equatable, CustomStringConvertible {
        case alreadyRunning(String)
        case unsafeFolder(String)
        case notASocket(String)
        case wire(HookWire.WireError)

        public var description: String {
            switch self {
            case .alreadyRunning(let path): "another HQ is already listening at \(path)"
            case .unsafeFolder(let path): "\(path) must be a folder owned by you, not a link"
            case .notASocket(let path): "\(path) exists and isn't a socket, so HQ won't remove it"
            case .wire(let error): error.description
            }
        }
    }

    struct State {
        var socket: Int32 = -1
        var running = false
        var runs: [String: Registration] = [:]
    }

    public let socketURL: URL
    let gate: any ApprovalGate
    let observe: @Sendable (Registration, JSONValue) -> Void
    let state = Mutex(State())
    /// How long a connection may take to send its request.
    static let requestTimeout = 5.0

    public init(
        socket: URL, gate: any ApprovalGate,
        observe: @escaping @Sendable (Registration, JSONValue) -> Void = { _, _ in }
    ) {
        socketURL = socket
        self.gate = gate
        self.observe = observe
    }

    // MARK: Runs

    /// Registers a run before it starts and returns its session token (passed to the CLI as `HQ_HOOK_TOKEN`).
    public func register(goal: String, task: String, sessionID: String) -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        arc4random_buf(&bytes, bytes.count)
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        let registration = Registration(goal: goal, task: task, sessionID: sessionID)
        state.withLock { $0.runs[Self.hash(token)] = registration }
        return token
    }

    public func attach(processGroup: pid_t, session: String) {
        state.withLock { state in
            for (key, run) in state.runs where run.sessionID == session { state.runs[key]?.processGroup = processGroup }
        }
    }

    public func unregister(session: String) {
        state.withLock { state in state.runs = state.runs.filter { $0.value.sessionID != session } }
    }

    public static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Socket

    public func start() throws {
        // A hook that hangs up early must never take HQ down with it.
        signal(SIGPIPE, SIG_IGN)
        let folder = socketURL.deletingLastPathComponent()
        try Self.prepare(folder: folder)
        try removeStaleSocket()
        var address: sockaddr_un
        do { address = try HookWire.address(socketURL.path) } catch let error as HookWire.WireError {
            throw ListenerError.wire(error)
        }
        let listening = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard listening >= 0 else { throw ListenerError.wire(.system("socket", errno)) }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listening, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(socketURL.path, 0o600) == 0, listen(listening, 16) == 0 else {
            let code = errno
            close(listening)
            throw ListenerError.wire(.system("bind", code))
        }
        state.withLock {
            $0.socket = listening
            $0.running = true
        }
        let thread = Thread { [self] in acceptLoop(listening) }
        thread.name = "HQ hook listener"
        thread.start()
    }

    public func stop() {
        let socket = state.withLock { state -> Int32 in
            state.running = false
            defer { state.socket = -1 }
            return state.socket
        }
        guard socket >= 0 else { return }
        close(socket)
        unlink(socketURL.path)
    }

    /// The run folder: created 0700 if missing; it must be a real folder owned by this user.
    static func prepare(folder: URL) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid() else {
            throw ListenerError.unsafeFolder(folder.path)
        }
        chmod(folder.path, 0o700)
    }

    /// A socket left by an HQ that crashed is removed; a live one means another HQ is running.
    func removeStaleSocket() throws {
        var info = stat()
        guard lstat(socketURL.path, &info) == 0 else { return }
        guard info.st_mode & S_IFMT == S_IFSOCK else { throw ListenerError.notASocket(socketURL.path) }
        if Self.accepts(socketURL.path) { throw ListenerError.alreadyRunning(socketURL.path) }
        unlink(socketURL.path)
    }

    /// Whether something accepts connections at `path`.
    static func accepts(_ path: String) -> Bool {
        guard var address = try? HookWire.address(path) else { return false }
        let probe = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(probe) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(probe, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        return result == 0
    }

    func acceptLoop(_ listening: Int32) {
        while state.withLock({ $0.running && $0.socket == listening }) {
            var poller = pollfd(fd: listening, events: Int16(POLLIN), revents: 0)
            guard poll(&poller, 1, 200) > 0 else { continue }
            let client = accept(listening, nil, nil)
            guard client >= 0 else { continue }
            Task.detached { [self] in await serve(client) }
        }
    }

    func serve(_ client: Int32) async {
        defer { close(client) }
        var noSignal: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        HookWire.setTimeout(Self.requestTimeout, on: client, option: SO_RCVTIMEO)
        HookWire.setTimeout(Self.requestTimeout, on: client, option: SO_SNDTIMEO)
        let reply: HookReply
        if let peer = Self.peer(client) {
            if let request = try? HookWire.readFrame(from: client) {
                reply = await handle(request, peerPID: peer)
            } else {
                reply = Self.refuse("HQ couldn't read the request")
            }
        } else {
            reply = Self.refuse("the caller isn't the owner's account")
        }
        guard let body = try? JSONEncoder().encode(reply), let frame = try? HookWire.frame(body) else { return }
        try? HookWire.writeAll(frame, to: client)
    }

    /// The peer's PID, if it runs as this user.
    static func peer(_ client: Int32) -> pid_t? {
        var uid: uid_t = 0
        var gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { return nil }
        var pid: pid_t = 0
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(client, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0 else { return nil }
        return pid
    }

    static func refuse(_ why: String) -> HookReply { HookReply(.deny, reason: Denial.badRequest(why).message) }
}

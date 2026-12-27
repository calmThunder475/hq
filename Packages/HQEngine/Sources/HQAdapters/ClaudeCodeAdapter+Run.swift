import Darwin
import Foundation
import HQModel
import Synchronization

extension ClaudeCodeAdapter {
    public func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        let sessionID = request.resume?.sessionID ?? request.sessionID ?? UUID().uuidString.lowercased()
        let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
        let registry = registry
        var hookEnvironment: [String: String] = [:]
        var tokenHash: String?
        if let registry {
            let token = registry.register(goal: request.goal, task: request.task, sessionID: sessionID)
            tokenHash = type(of: registry).hash(token)
            hookEnvironment = ["HQ_HOOK_SOCKET": registry.socketURL.path, "HQ_HOOK_TOKEN": token]
        }
        let release: @Sendable () -> Void = { registry?.unregister(session: sessionID) }
        do {
            let settings = try writeSettings(for: request, sessionID: sessionID)
            var fds: [Int32] = [0, 0]
            guard pipe(&fds) == 0 else { throw ProcessGroupError.spawnFailed(errno) }
            let identity: ProcessIdentity
            do {
                identity = try ProcessGroup.spawn(
                    executable.path, arguments: arguments(for: request, sessionID: sessionID, settings: settings),
                    directory: request.workingDirectory, output: logFolder.appending(path: "\(sessionID).stderr"),
                    environment: environment(for: request, hook: hookEnvironment), pipe: fds[1],
                    suspended: true)
            } catch {
                close(fds[0])
                close(fds[1])
                throw error
            }
            close(fds[1])
            registry?.attach(processGroup: identity.pgid, session: sessionID)
            kill(identity.pid, SIGCONT)
            let raw = rawStreamFolder.flatMap { Self.openPrivate($0.appending(path: "\(sessionID).jsonl")) }
            let reader = StreamReader(
                descriptor: fds[0], identity: identity, parser: parser, continuation: continuation,
                watchdog: handshakeWatchdog, clock: clock, raw: raw, onEnd: release)
            reader.start()
            let grace = stopGrace
            let clock = clock
            return AgentRun(sessionID: sessionID, events: events, process: identity, tokenHash: tokenHash) {
                Task.detached { await ProcessGroup.stop(identity, grace: grace, clock: clock) }
            }
        } catch {
            release()
            continuation.yield(.unknown("HQ couldn't start claude: \(error)"))
            continuation.yield(.exited(status: 127))
            continuation.finish()
            return AgentRun(sessionID: sessionID, events: events) {}
        }
    }

    /// A new 0600 file for appending, never through a symlink; nil if it can't be made.
    static func openPrivate(_ url: URL) -> FileHandle? {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
        return descriptor >= 0 ? FileHandle(fileDescriptor: descriptor, closeOnDealloc: true) : nil
    }

    /// The per-run settings file, 0600 in a 0700 folder; it is never written into the worktree.
    func writeSettings(for request: RunRequest, sessionID: String) throws -> URL {
        for folder in [settingsFolder, logFolder] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let url = settingsFolder.appending(path: "\(sessionID).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(settings(for: request))
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
        }
        defer { close(descriptor) }
        _ = data.withUnsafeBytes { write(descriptor, $0.baseAddress, data.count) }
        return url
    }
}

/// Reads the CLI's stdout on its own thread, one stream-json line at a time, and ends with `.exited`. If
/// `system/init` hasn't arrived when the watchdog fires, the run's group is stopped.
final class StreamReader: Sendable {
    let descriptor: Int32
    let identity: ProcessIdentity
    let parser: any LineParser
    let continuation: AsyncStream<AgentEvent>.Continuation
    let watchdog: Duration
    let clock: any EngineClock
    let raw: FileHandle?
    let onEnd: @Sendable () -> Void
    let initialized = Mutex(false)

    init(
        descriptor: Int32, identity: ProcessIdentity, parser: any LineParser,
        continuation: AsyncStream<AgentEvent>.Continuation, watchdog: Duration, clock: any EngineClock,
        raw: FileHandle?, onEnd: @escaping @Sendable () -> Void
    ) {
        self.clock = clock
        self.raw = raw
        self.onEnd = onEnd
        self.descriptor = descriptor
        self.identity = identity
        self.parser = parser
        self.continuation = continuation
        self.watchdog = watchdog
    }

    func start() {
        let thread = Thread { [self] in read() }
        thread.name = "agent stream \(identity.pid)"
        thread.start()
        let identity = identity
        let watchdog = watchdog
        Task.detached { [self] in
            try? await clock.sleep(for: watchdog)
            guard !initialized.withLock({ $0 }) else { return }
            await ProcessGroup.stop(identity, grace: .seconds(2), clock: clock)
        }
    }

    func read() {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = Darwin.read(descriptor, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            buffer.append(contentsOf: chunk[0..<count])
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                emit(buffer[buffer.startIndex..<newline])
                buffer.removeSubrange(buffer.startIndex...newline)
            }
        }
        if !buffer.isEmpty { emit(buffer[...]) }
        close(descriptor)
        var status: Int32 = 0
        while waitpid(identity.pid, &status, 0) < 0, errno == EINTR {}
        let code: Int32 = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        onEnd()
        continuation.yield(.exited(status: code))
        continuation.finish()
    }

    func emit(_ line: Data.SubSequence) {
        guard let text = String(bytes: line, encoding: .utf8), !text.isEmpty else { return }
        raw?.write(Data((parser.redactor.redact(text) + "\n").utf8))
        for event in parser.parse(line: text) {
            if case .initialized = event { initialized.withLock { $0 = true } }
            continuation.yield(event)
        }
    }
}

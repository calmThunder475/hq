import Darwin
import Foundation

/// Sends one frame to the listener and reads the reply: a bounded connect, then a bounded read.
public enum HookClient {
    public static let connectTimeout = 2.0
    public static let readTimeout = 45.0

    public static func exchange(
        socketPath: String, request: Data, connectTimeout: Double = connectTimeout,
        readTimeout: Double = readTimeout
    ) throws -> Data {
        var address = try HookWire.address(socketPath)
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { throw HookWire.WireError.system("socket", errno) }
        defer { close(socket) }
        var noSignal: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        try connect(socket, &address, timeout: connectTimeout)
        HookWire.setTimeout(readTimeout, on: socket, option: SO_RCVTIMEO)
        HookWire.setTimeout(readTimeout, on: socket, option: SO_SNDTIMEO)
        try HookWire.writeAll(try HookWire.frame(request), to: socket)
        return try HookWire.readFrame(from: socket)
    }

    /// A non-blocking connect that gives up after `timeout`.
    static func connect(_ socket: Int32, _ address: inout sockaddr_un, timeout: Double) throws {
        let flags = fcntl(socket, F_GETFL)
        _ = fcntl(socket, F_SETFL, flags | O_NONBLOCK)
        defer { _ = fcntl(socket, F_SETFL, flags) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if result == 0 { return }
        guard errno == EINPROGRESS else { throw HookWire.WireError.system("connect", errno) }
        var poller = pollfd(fd: socket, events: Int16(POLLOUT), revents: 0)
        let ready = poll(&poller, 1, Int32(timeout * 1000))
        guard ready > 0 else { throw HookWire.WireError.timedOut }
        var error: Int32 = 0
        var length = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(socket, SOL_SOCKET, SO_ERROR, &error, &length)
        guard error == 0 else { throw HookWire.WireError.system("connect", error) }
    }
}

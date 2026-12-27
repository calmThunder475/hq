import Darwin
import Foundation

/// The wire between `hq-hook` and HQ's listener: one request frame, one reply frame, then the connection closes.
/// A frame is a 4-byte big-endian length and that many bytes of JSON, at most `maxFrame`.
public enum HookWire {
    public static let version = 1
    public static let maxFrame = 1 << 20
    /// The environment `hq-hook` reads: the listener's socket and the run's session token.
    public static let socketVariable = "HQ_HOOK_SOCKET"
    public static let tokenVariable = "HQ_HOOK_TOKEN"

    public enum WireError: Error, Equatable, CustomStringConvertible {
        case tooLarge(Int)
        case closed
        case timedOut
        case system(String, Int32)
        case pathTooLong(Int)

        public var description: String {
            switch self {
            case .tooLarge(let size): "a frame of \(size) bytes is over the \(HookWire.maxFrame)-byte limit"
            case .closed: "the connection closed early"
            case .timedOut: "timed out"
            case .system(let call, let code): "\(call) failed: \(String(cString: strerror(code)))"
            case .pathTooLong(let length): "the socket path is \(length) bytes; macOS allows 103"
            }
        }
    }

    public static func frame(_ json: Data) throws -> Data {
        guard json.count <= maxFrame else { throw WireError.tooLarge(json.count) }
        var length = UInt32(json.count).bigEndian
        return Data(bytes: &length, count: 4) + json
    }

    /// Reads one frame from a socket whose receive timeout is already set.
    public static func readFrame(from socket: Int32) throws -> Data {
        let header = try readExactly(4, from: socket)
        let length = header.withUnsafeBytes { Int(UInt32(bigEndian: $0.loadUnaligned(as: UInt32.self))) }
        guard length <= maxFrame else { throw WireError.tooLarge(length) }
        return try readExactly(length, from: socket)
    }

    static func readExactly(_ count: Int, from socket: Int32) throws -> Data {
        var data = Data(count: count)
        var done = 0
        while done < count {
            let read = data.withUnsafeMutableBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return 0 }
                return Darwin.read(socket, base.advanced(by: done), count - done)
            }
            if read == 0 { throw WireError.closed }
            if read < 0 {
                if errno == EINTR { continue }
                throw errno == EAGAIN || errno == EWOULDBLOCK ? WireError.timedOut : WireError.system("read", errno)
            }
            done += read
        }
        return data
    }

    public static func writeAll(_ data: Data, to socket: Int32) throws {
        var done = 0
        while done < data.count {
            let written = data.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return 0 }
                // send, not write: SO_NOSIGPIPE covers send, so a peer that hung up can't kill the process.
                return Darwin.send(socket, base.advanced(by: done), data.count - done, 0)
            }
            if written < 0 {
                if errno == EINTR { continue }
                throw WireError.system("write", errno)
            }
            done += written
        }
    }

    /// A `sockaddr_un` for `path`, or `pathTooLong`.
    public static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw WireError.pathTooLong(bytes.count) }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    public static func setTimeout(_ seconds: Double, on socket: Int32, option: Int32) {
        var time = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000))
        setsockopt(socket, SOL_SOCKET, option, &time, socklen_t(MemoryLayout<timeval>.size))
    }
}

/// What HQ answers: `allow` or `deny` for PreToolUse, `ack` for everything else.
public struct HookReply: Codable, Sendable, Equatable {
    public enum Verdict: String, Codable, Sendable { case allow, deny, ack }
    public var verdict: Verdict
    public var reason: String?

    public init(_ verdict: Verdict, reason: String? = nil) {
        self.verdict = verdict
        self.reason = reason
    }
}

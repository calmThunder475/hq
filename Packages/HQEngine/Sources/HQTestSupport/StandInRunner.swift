import Darwin
import Foundation
import HQModel
import Synchronization

/// A stand-in for a local models' runner: it answers on this Mac's own address only, on a port of its own, with what the
/// test says. No model runs.
public final class StandInRunner: Sendable {
    public typealias Answer = @Sendable (_ path: String, _ body: [String: JSONValue]) -> String?
    public let port: Int
    private let descriptor: Int32
    private let seen = Mutex<[(path: String, body: [String: JSONValue])]>([])
    public var asked: [String] { seen.withLock { $0.map(\.path) } }
    public var bodies: [[String: JSONValue]] { seen.withLock { $0.map(\.body) } }

    public init(_ answer: @escaping Answer) throws {
        descriptor = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let descriptor = descriptor
        let isBound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, size) == 0 && listen(descriptor, 8) == 0 && getsockname(descriptor, $0, &size) == 0
            }
        }
        guard isBound else { throw POSIXError(.EADDRNOTAVAIL) }
        port = Int(in_port_t(bigEndian: address.sin_port))
        let thread = Thread { [weak self] in
            while true {
                let client = accept(descriptor, nil, nil)
                guard client >= 0 else { return }
                self?.serve(client, answer)
                close(client)
            }
        }
        thread.start()
    }

    public func stop() {
        shutdown(descriptor, SHUT_RDWR)
        close(descriptor)
    }

    private func serve(_ client: Int32, _ answer: Answer) {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        let end = Data("\r\n\r\n".utf8)
        var needed = Int.max
        while data.count < needed {
            let count = read(client, &buffer, buffer.count)
            guard count > 0 else { return }
            data.append(contentsOf: buffer.prefix(count))
            if needed == .max, let head = data.range(of: end) {
                let lines = Self.text(data[..<head.lowerBound]).lowercased()
                let length = lines.components(separatedBy: "content-length: ").dropFirst().first
                needed = head.upperBound + (length.flatMap { Int($0.prefix { $0.isNumber }) } ?? 0)
            }
        }
        guard let head = data.range(of: end) else { return }
        let path =
            Self.text(data[..<head.lowerBound]).split(separator: " ").dropFirst().first ?? ""
        let body = (try? JSONDecoder().decode([String: JSONValue].self, from: data[head.upperBound...])) ?? [:]
        seen.withLock { $0.append((String(path), body)) }
        let reply = answer(String(path), body)
        let status = reply == nil ? "404 Not Found" : reply?.hasPrefix("->") == true ? "302 Found" : "200 OK"
        let place = reply.flatMap { $0.hasPrefix("->") ? "Location: \($0.dropFirst(2))\r\n" : nil } ?? ""
        let text = place.isEmpty ? reply ?? "{}" : ""
        let answer =
            "HTTP/1.1 \(status)\r\n\(place)Content-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n\(text)"
        _ = answer.withCString { write(client, $0, strlen($0)) }
    }

    private static func text(_ data: Data) -> String { String(bytes: data, encoding: .utf8) ?? "" }

    /// One model that can use tools, one that can't, and two that run on somebody's server.
    public static let tags = #"""
        {"models":[{"name":"small:1b","digest":"aaa"},{"name":"big:120b-cloud","digest":"bbb"},
        {"name":"far:7b","digest":"ccc","remote_host":"https://example.com","remote_model":"far"},
        {"name":"tools:7b","digest":"dddddddddddddddd"}]}
        """#

    public static func about(_ body: [String: JSONValue]) -> String {
        body["model"]?.stringValue == "small:1b" ? #"{"capabilities":["completion"]}"# : #"{"capabilities":["tools"]}"#
    }

    /// The reply of a model that wants a tool, or that has finished.
    public static func wants(_ tool: String, _ arguments: [String: JSONValue]) -> String {
        let call = JSONValue.object(["function": .object(["name": .string(tool), "arguments": .object(arguments)])])
        return JSONValue.object([
            "message": .object(["role": "assistant", "content": "", "tool_calls": .array([call])]),
            "prompt_eval_count": 10, "eval_count": 5,
        ]).encodedString
    }

    public static func says(_ text: String) -> String {
        JSONValue.object([
            "message": .object(["role": "assistant", "content": .string(text)]), "prompt_eval_count": 10,
            "eval_count": 5,
        ]).encodedString
    }
}

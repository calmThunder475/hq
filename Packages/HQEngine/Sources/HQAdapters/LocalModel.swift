import Darwin
import Foundation
import HQModel

/// The runner a person installed for local models (Ollama's interface), on this Mac only (owner change 20). HQ never
/// installs one, never downloads a model and never uses a model that runs on somebody's server.
public struct LocalRunner: Sendable {
    public struct Model: Sendable, Equatable {
        public let name: String
        public let digest: String
        /// A name for the self-test's result: another model, or the same one updated, is tested again.
        public var version: String {
            name.map { $0.isLetter || $0.isNumber || ".-".contains($0) ? String($0) : "-" }.joined()
                + "-" + digest.prefix(12)
        }
    }

    public enum Look: Sendable, Equatable {
        case notRunning
        /// Another computer could use it: it listens on more than this Mac's own address.
        case exposed
        /// It has no model that can use tools here.
        case noModel
        case ready([Model])
    }

    public let port: Int
    /// This Mac's addresses on its networks, where the runner must not answer.
    public var otherAddresses: @Sendable () -> [String] = { LocalRunner.networkAddresses() }

    public init(port: Int = 11434) { self.port = port }

    var root: URL { URL(string: "http://127.0.0.1:\(port)") ?? URL(filePath: "/") }

    public func look() async -> Look {
        guard let list: ModelList = try? await get("api/tags") else { return .notRunning }
        if otherAddresses().contains(where: { Self.answers($0, port) }) { return .exposed }
        var models: [Model] = []
        for entry in list.models where !entry.isElsewhere {
            guard let about: About = try? await post("api/show", ["model": .string(entry.name)], seconds: 15) else {
                continue
            }
            if !about.isElsewhere, about.capabilities?.contains("tools") == true {
                models.append(Model(name: entry.name, digest: entry.digest ?? ""))
            }
        }
        return models.isEmpty ? .noModel : .ready(models)
    }

    struct ModelList: Decodable { var models: [Entry] }
    struct Entry: Decodable {
        var name: String
        var digest: String?
        var remoteHost: String?
        var remoteModel: String?
        var isElsewhere: Bool {
            !(remoteHost ?? "").isEmpty || !(remoteModel ?? "").isEmpty || name.hasSuffix("cloud")
        }
    }
    struct About: Decodable {
        var capabilities: [String]?
        var remoteHost: String?
        var remoteModel: String?
        var isElsewhere: Bool { !(remoteHost ?? "").isEmpty || !(remoteModel ?? "").isEmpty }
    }

    func get<Answer: Decodable>(_ path: String) async throws -> Answer {
        try await send(URLRequest(url: root.appending(path: path), timeoutInterval: 5))
    }

    func post<Answer: Decodable>(_ path: String, _ body: [String: JSONValue], seconds: TimeInterval) async throws
        -> Answer
    {
        var request = URLRequest(url: root.appending(path: path), timeoutInterval: seconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return try await send(request)
    }

    private func send<Answer: Decodable>(_ request: URLRequest) async throws -> Answer {
        let (data, response) = try await Self.session.data(for: request, delegate: StaysHere())
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let said = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw LocalModelError.refused(said ?? "it gave no answer")
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Answer.self, from: data)
    }

    /// No proxy, no cache, no cookies: a request goes to this Mac and nowhere else.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.timeoutIntervalForResource = 1_800
        return URLSession(configuration: configuration)
    }()

    private final class StaysHere: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? { nil }
    }

    static func networkAddresses() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0?.pointee.ifa_next }).compactMap { entry -> String? in
            guard let address = entry?.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { return nil }
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard
                getnameinfo(
                    address, socklen_t(address.pointee.sa_len), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST)
                    == 0
            else { return nil }
            let text = String(cString: name)
            return text.hasPrefix("127.") ? nil : text
        }
    }

    /// Whether something takes a connection there, within half a second.
    static func answers(_ address: String, _ port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        var target = sockaddr_in()
        target.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        target.sin_family = sa_family_t(AF_INET)
        target.sin_port = in_port_t(port).bigEndian
        guard inet_pton(AF_INET, address, &target.sin_addr) == 1 else { return false }
        let result = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var waiting = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard poll(&waiting, 1, 500) == 1 else { return false }
        var problem: Int32 = 0
        var size = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &problem, &size) == 0 && problem == 0
    }
}

enum LocalModelError: Error, CustomStringConvertible {
    case refused(String)

    var description: String {
        switch self {
        case .refused(let why): "the local runner says: \(why)"
        }
    }
}

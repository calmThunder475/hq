import Foundation
import Network
import Testing

@testable import HQAdapters

/// macOS keeps apps from plain http: HQ itself, not only its engine, must be able to ask a runner on this Mac.
@Suite("A local model's runner, from inside HQ")
struct LocalRunnerTests {
    @Test func theAppMayAskThisMac() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let reply = "HTTP/1.1 200 OK\r\nContent-Length: 13\r\nConnection: close\r\n\r\n{\"models\":[]}"
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            listener.start(queue: .global())
        }
        defer { listener.cancel() }
        let port = try #require(listener.port?.rawValue)
        #expect(await LocalRunner(port: Int(port)).look() == .noModel, "it was reached, and has no model")
    }
}

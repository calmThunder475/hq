import Darwin
import Foundation
import HQAdapters
import HQModel

/// A longer command of one of the brains' own programs, such as its installer or its sign-in: its own process group, ended
/// when the task that started it is cancelled or its time is up.
struct ToolProcess {
    let executable: URL
    var arguments: [String] = []
    var environment: [String: String]
    var directory: URL
    var limit: Duration
    var clock: any EngineClock

    enum Ending: Equatable {
        case exited(Int32)
        /// Cancelled, out of time or no longer needed: HQ ended it.
        case stopped
    }

    /// What it prints is thrown away when nobody asked for it, so nothing it says can end up in HQ.
    func run(output: (@Sendable (String) -> Bool)? = nil, asking lines: [String] = []) async throws -> Ending {
        try Task.checkCancellation()
        let printed = FileManager.default.temporaryDirectory.appending(path: "hq-tool-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: printed) }
        var ends: [Int32] = [-1, -1]
        if !lines.isEmpty {
            guard pipe(&ends) == 0 else { throw ProcessGroupError.spawnFailed(errno) }
            _ = fcntl(ends[1], F_SETNOSIGPIPE, 1)
        }
        defer { if ends[1] >= 0 { close(ends[1]) } }
        let identity: ProcessIdentity
        do {
            defer { if ends[0] >= 0 { close(ends[0]) } }
            identity = try ProcessGroup.spawn(
                executable.path, arguments: arguments, directory: directory, output: output == nil ? nil : printed,
                environment: environment, input: lines.isEmpty ? nil : ends[0])
        }
        return await follow(identity, printed, output, lines, to: ends[1])
    }

    private func follow(
        _ identity: ProcessIdentity, _ printed: URL, _ output: (@Sendable (String) -> Bool)?, _ lines: [String],
        to input: Int32
    ) async -> Ending {
        let deadline = clock.now().addingTimeInterval(limit.timeInterval)
        var asked = 0, status: Int32 = 0
        while true {
            let ended = waitpid(identity.pid, &status, WNOHANG) == identity.pid
            let text = output == nil ? "" : (try? String(contentsOf: printed, encoding: .utf8)) ?? ""
            let isDone = output?(text) ?? false
            if ended { return .exited(status & 0x7f == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)) }
            if isDone || Task.isCancelled || clock.now() >= deadline { break }
            // Each question waits for the answer to the one before it.
            if asked < lines.count, asked == 0 || JSONLine.answer(asked, in: text) != nil {
                let line = lines[asked] + "\n"
                _ = line.withCString { write(input, $0, strlen($0)) }
                asked += 1
            }
            try? await clock.sleep(for: .milliseconds(100))
        }
        // Not a child of the cancelled task, whose waits end at once.
        let clock = clock
        await Task.detached {
            let stopping = Task { await ProcessGroup.stop(identity, grace: .seconds(2), clock: clock) }
            var status: Int32 = 0
            while waitpid(identity.pid, &status, WNOHANG) == 0 { try? await clock.sleep(for: .milliseconds(50)) }
            _ = await stopping.value
        }.value
        return .stopped
    }
}

/// Gemini CLI's own protocol for programs that drive it (ACP): one JSON object per line.
enum JSONLine {
    static func ask(_ id: Int, _ method: String, _ params: JSONValue) -> String {
        JSONValue.object([
            "jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method), "params": params,
        ]).encodedString
    }

    /// Whether the question with this id was answered: true with a result, false with an error, nil not yet.
    static func answer(_ id: Int, in text: String) -> Bool? {
        for line in text.split(separator: "\n") {
            guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)),
                object["id"]?.intValue == id, object["method"] == nil
            else { continue }
            return object["error"] == nil
        }
        return nil
    }
}

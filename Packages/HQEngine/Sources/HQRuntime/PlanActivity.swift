import Foundation
import HQAdapters

/// A CEO planning run in progress, as the goal's row describes it.
struct PlanActivity: Sendable {
    /// The goal's first, second, third… planning run.
    var run: Int
    var started: Date
    /// The run's session log, whose last line is the last thing it sent.
    var log: String?

    private struct Line: Decodable {
        var time: Double
        var payload: String
    }

    /// "CEO run 2 started at 4:45 PM, 1 min 20 s ago. Last event 3 s ago: thinking."
    func line(now: Date) -> String {
        let clock = started.formatted(date: .omitted, time: .shortened)
        let start = "CEO run \(run) started at \(clock), \(Self.span(now.timeIntervalSince(started))) ago."
        guard let last = lastEvent() else { return start + " Nothing heard from it yet." }
        return start + " Last event \(Self.span(now.timeIntervalSince(last.at))) ago: \(last.doing)."
    }

    static func span(_ seconds: TimeInterval) -> String {
        let whole = max(Int(seconds), 0)
        return whole < 60 ? "\(whole) s" : "\(whole / 60) min \(whole % 60) s"
    }

    /// Read from the end of the log: only its last line matters.
    func lastEvent() -> (at: Date, doing: String)? {
        guard let log, let file = FileHandle(forReadingAtPath: log) else { return nil }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: size > 65_536 ? size - 65_536 : 0)
        guard let data = try? file.readToEnd(), let text = data.split(separator: UInt8(ascii: "\n")).last,
            let line = try? JSONDecoder().decode(Line.self, from: Data(text))
        else { return nil }
        let event = try? JSONDecoder().decode(AgentEvent.self, from: Data(line.payload.utf8))
        return (Date(timeIntervalSince1970: line.time), event.map(Self.doing) ?? "working")
    }

    static func doing(_ event: AgentEvent) -> String {
        switch event {
        case .hookResponse, .initialized: "getting ready"
        case .text: "writing"
        case .toolStart(_, let name, _): "using \(name)"
        case .toolResult: "reading what it found"
        case .result, .exited: "finishing"
        case .other(let kind) where kind.contains("thinking"): "thinking"
        default: "working"
        }
    }
}

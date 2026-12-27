import Foundation
import HQModel

/// Asks the CLI which models it offers: its `initialize` handshake, with no prompt, so no model runs and no quota
/// is used. It starts in an empty folder with no tools, no saved session and only the owner's own sign-in.
public enum ModelProbe {
    static let request = #"{"type":"control_request","request_id":"hq-models","request":{"subtype":"initialize"}}"#
    static let arguments = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--restricted",
        "--strict-mcp-config", "--permission-mode", "dontAsk", "--tools", "", "--no-session-persistence",
    ]

    public static func read(_ cli: URL) -> ModelCatalog? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-models-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "request.jsonl")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data((request + "\n").utf8).write(to: input)
        } catch { return nil }
        return Command.run(cli.path, arguments, timeout: 15, input: input, directory: folder)
            .flatMap(ModelCatalog.parse)
    }
}

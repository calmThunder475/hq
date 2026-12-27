import Foundation
import HQModel

/// The tools a local model may ask for. HQ carries them out itself, so there is no command and nothing for the internet, and
/// a path outside the run's own folders is refused here, before HQ's gate is even asked.
struct LocalTools {
    let folder: URL
    let limits: RunLimits
    static let readLimit = 40_000, listLimit = 400, matchLimit = 100, searchedFile = 1_000_000

    struct Refusal: Error, CustomStringConvertible { let description: String }

    /// The name the model sees, and the one HQ's gate and records use.
    enum Tool: String, CaseIterable {
        case readFile = "read_file", listFiles = "list_files", search, writeFile = "write_file", editFile = "edit_file"

        var name: String {
            switch self {
            case .readFile: "Read"
            case .listFiles: "Glob"
            case .search: "Grep"
            case .writeFile: "Write"
            case .editFile: "Edit"
            }
        }
        var about: String {
            switch self {
            case .readFile: "Read a text file."
            case .listFiles: "List the files in a folder and its folders."
            case .search: "Find the lines that contain a text, in every file of a folder."
            case .writeFile: "Write a whole text file, making it if it isn't there."
            case .editFile: "Replace one piece of text in a file. The old text must be there exactly once."
            }
        }
        var fields: [String] {
            switch self {
            case .readFile, .listFiles: ["path"]
            case .search: ["path", "text"]
            case .writeFile: ["path", "content"]
            case .editFile: ["path", "old_text", "new_text"]
            }
        }
        var writes: Bool { self == .writeFile || self == .editFile }
    }

    var offered: [Tool] { Tool.allCases.filter { limits.tools.contains($0.name) } }

    /// As the runner's interface wants them.
    var described: JSONValue {
        .array(
            offered.map { tool in
                let fields = tool.fields.map { ($0, JSONValue.object(["type": "string"])) }
                return .object([
                    "type": "function",
                    "function": .object([
                        "name": .string(tool.rawValue), "description": .string(tool.about),
                        "parameters": .object([
                            "type": "object", "properties": .object(Dictionary(uniqueKeysWithValues: fields)),
                            "required": .array(tool.fields.map { .string($0) }),
                        ]),
                    ]),
                ])
            })
    }

    private var writable: [URL] { (limits.worktreeWritable ? [folder] : []) + limits.writable }
    private var readable: [URL] { [folder] + limits.writable + limits.readOnly }

    /// The file itself, links followed, when the run may use it like that.
    func place(_ path: String, writing: Bool) throws -> URL {
        let named = path.hasPrefix("/") ? URL(filePath: path) : folder.appending(path: path.isEmpty ? "." : path)
        let real = Self.real(named)
        let roots = (writing ? writable : readable).map(Self.real)
        guard roots.contains(where: { Self.holds($0, real) }) else {
            throw Refusal(description: "\(path) is outside the folders you may \(writing ? "change" : "read").")
        }
        // Git is HQ's job.
        if writing, real.pathComponents.contains(".git") { throw Refusal(description: "Git's own files are HQ's.") }
        return real
    }

    static func holds(_ root: URL, _ file: URL) -> Bool {
        let (root, file) = (root.pathComponents, file.pathComponents)
        return file.starts(with: root)
    }

    /// Links followed in the part of the path that exists; the rest is taken as named.
    static func real(_ url: URL) -> URL {
        var known = url.standardizedFileURL, rest: [String] = []
        while known.path != "/", realpath(known.path, nil).map({ free($0) }) == nil {
            // A link to nowhere would be followed when written, so it counts as outside.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: known.path)) != nil {
                return URL(filePath: "/")
            }
            rest.insert(known.lastPathComponent, at: 0)
            known.deleteLastPathComponent()
        }
        guard let found = realpath(known.path, nil) else { return URL(filePath: "/") }
        defer { free(found) }
        return rest.reduce(URL(filePath: String(cString: found))) { $0.appending(path: $1) }
    }

    func use(_ tool: Tool, _ given: [String: JSONValue], at file: URL) throws -> String {
        func field(_ name: String) throws -> String {
            guard let text = given[name]?.stringValue else { throw Refusal(description: "\(name) is missing.") }
            return text
        }
        switch tool {
        case .readFile:
            let text = try String(contentsOf: file, encoding: .utf8)
            return text.count > Self.readLimit ? text.prefix(Self.readLimit) + "\n[cut here]" : text
        case .listFiles:
            let names = files(in: file)
            return names.prefix(Self.listLimit).joined(separator: "\n")
                + (names.count > Self.listLimit ? "\n[more left out]" : "")
        case .search: return try search(try field("text"), in: file)
        case .writeFile:
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try field("content").write(to: file, atomically: true, encoding: .utf8)
            return "Written."
        case .editFile:
            let text = try String(contentsOf: file, encoding: .utf8), old = try field("old_text")
            guard !old.isEmpty, text.components(separatedBy: old).count == 2 else {
                throw Refusal(description: "The old text isn't there exactly once.")
            }
            try text.replacingOccurrences(of: old, with: try field("new_text")).write(
                to: file, atomically: true, encoding: .utf8)
            return "Changed."
        }
    }

    /// Names below a folder, without links and Git's own files.
    private func files(in folder: URL) -> [String] {
        guard let walk = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        var names: [String] = []
        while let name = walk.nextObject() as? String, names.count <= Self.listLimit * 5 {
            if name == ".git" || name.hasSuffix("/.git") {
                walk.skipDescendants()
            } else if walk.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                names.append(name)
            }
        }
        return names.sorted()
    }

    private func search(_ text: String, in folder: URL) throws -> String {
        guard !text.isEmpty else { throw Refusal(description: "text is empty.") }
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder)
        let places = isFolder.boolValue ? files(in: folder).map { ($0, folder.appending(path: $0)) } : [("", folder)]
        var found: [String] = []
        for (name, file) in places where found.count < Self.matchLimit {
            guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.searchedFile,
                let body = try? String(contentsOf: file, encoding: .utf8)
            else { continue }
            for (number, line) in body.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.localizedCaseInsensitiveContains(text) {
                found.append("\(name):\(number + 1): \(line.prefix(200))")
            }
        }
        return found.isEmpty ? "Nothing found." : found.prefix(Self.matchLimit).joined(separator: "\n")
    }
}

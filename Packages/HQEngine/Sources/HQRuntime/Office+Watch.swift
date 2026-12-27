import Foundation
import HQGit
import HQModel
import HQOrchestrator
import HQStore

/// What Watch shows of someone's work at one moment. Text has passed the redactor; pictures and PDFs are shown as saved.
public struct WatchView: Sendable, Equatable {
    /// How a file can be shown besides its changes.
    public enum Preview: Sendable, Equatable {
        case text(String)
        case markdown(String)
        case table([[String]])
        /// The page, and the only folder it may read from.
        case web(URL, within: URL)
        case image(URL)
        case pdf(URL)
        case quickLook(URL)
    }
    public struct File: Sendable, Equatable {
        public var name: String
        public var saved: Date
        public var preview: Preview
        /// Empty for documents outside the project's files.
        public var changes: [DiffLine]
    }

    public var goalTitle: String
    public var taskTitle: String
    public var isRunning: Bool
    public var file: File?
    /// What they changed last, newest first, to pick from.
    public var files: [String] = []
    /// Commands and what came of them.
    public var terminal: [LogLine] = []
    /// Pages they opened.
    public var sources: [String] = []
}

/// Where one employee's work is.
struct WatchTarget: Sendable, Equatable {
    var goalTitle: String
    var taskTitle: String
    var isRunning: Bool
    var repo: GoalRepo?
    var worktree: URL?
    var scratch: URL
    /// The documents the plan asks of this task.
    var documents: [String]
    var log: URL?

    var folders: [URL] { [worktree, scratch, log?.deletingLastPathComponent()].compactMap(\.self) }
}

extension Office {
    /// The live view of someone's work: a new one within a second of every change, for as long as somebody reads the
    /// stream. `file` pins one file; without it the newest is shown. It only reads.
    nonisolated public func watch(_ employee: String, file: String? = nil) -> AsyncStream<WatchView?> {
        let reader = WatchReader(git: git, redactor: store.redactor), clock = setup.clock
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { views in
            let work = Task {
                let (ticks, tick) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
                // They may go on to another task.
                let heart = Task {
                    while !Task.isCancelled {
                        tick.yield()
                        try? await clock.sleep(for: .seconds(2))
                    }
                }
                var target: WatchTarget?, folders: FolderWatch?, last: WatchView??
                for await _ in ticks {
                    let next = await self.watchTarget(employee)
                    if next?.folders != target?.folders || folders == nil {
                        folders?.stop()
                        folders = next.flatMap { FolderWatch($0.folders) { tick.yield() } }
                    }
                    target = next
                    let view = next.map { reader.read($0, file: file) }
                    if last != .some(view) { views.yield(view) }
                    last = .some(view)
                }
                heart.cancel()
                folders?.stop()
            }
            views.onTermination = { _ in work.cancel() }
        }
    }

    func watchTarget(_ employee: String) -> WatchTarget? {
        guard let now = try? now(of: employee, lines: 0), let goal = try? store.goal(now.goal) else { return nil }
        let record = try? store.tasks(goal: goal.id).first { $0.id == now.task.id }
        let repo = goal.repoJson.flatMap { try? JSONDecoder().decode(GoalRepo.self, from: Data($0.utf8)) }
        let plan = goal.planJson.flatMap { try? JSONDecoder().decode(Plan.self, from: Data($0.utf8)) }
        let wanted = plan?.tasks.first { $0.id == now.task.id }?.doneWhen.compactMap { item -> String? in
            if case .file(let file) = item { file } else { nil }
        }
        let worktree = record?.worktree.map { URL(filePath: $0) }
        return WatchTarget(
            goalTitle: goal.title, taskTitle: now.task.title, isRunning: now.isRunning, repo: repo,
            worktree: worktree.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil },
            scratch: setup.paths.scratch.appending(path: goal.id, directoryHint: .isDirectory), documents: wanted ?? [],
            log: now.logPath.map { URL(filePath: $0) })
    }
}

/// Reads one moment of a target's work.
struct WatchReader: Sendable {
    static let largestText = 1_000_000
    static let mostFiles = 12
    let git: HQGit
    let redactor: Redactor

    private struct Found {
        var name: String
        var url: URL
        var root: URL
        var saved: Date
        var isNew = false
        var isDocument = false
    }

    func read(_ target: WatchTarget, file picked: String?) -> WatchView {
        var view = WatchView(goalTitle: target.goalTitle, taskTitle: target.taskTitle, isRunning: target.isRunning)
        let log = target.log.map { Office.log(at: $0, redactor: redactor, within: target.worktree, count: 200) } ?? []
        view.terminal = Array(log.filter { $0.kind == .trouble || $0.tool == "Bash" }.suffix(40))
        view.sources = log.filter { $0.tool == "WebFetch" }.compactMap(\.detail).reduce(into: []) {
            if !$0.contains($1) { $0.append($1) }
        }
        let found = files(target, written: log.filter { ["Write", "Edit", "MultiEdit"].contains($0.tool) })
        view.files = found.map(\.name)
        guard let shown = found.first(where: { $0.name == picked }) ?? found.first else { return view }
        let preview = preview(shown)
        view.file = WatchView.File(
            name: shown.name, saved: shown.saved, preview: preview, changes: changes(shown, preview, target))
        return view
    }

    // MARK: Files

    private func files(_ target: WatchTarget, written: [LogLine]) -> [Found] {
        var found: [Found] = []
        if let worktree = target.worktree, let repo = target.repo {
            for change in (try? git.liveChanges(repo, worktree: worktree)) ?? [] {
                guard var file = Self.file(change.path, in: worktree) else { continue }
                file.isNew = change.isNew
                found.append(file)
            }
        }
        // The goal's documents are in one folder for everyone: only what this task was asked for, or wrote.
        let documents = target.scratch.appending(path: "docs")
        let names = (FileManager.default.enumerator(atPath: documents.path)?.allObjects as? [String] ?? [])
            .map { "docs/\($0)" }
        for name in names
        where target.documents.contains(name) || written.contains(where: { $0.detail?.hasSuffix(name) == true }) {
            guard var file = Self.file(name, in: target.scratch) else { continue }
            file.isDocument = true
            found.append(file)
        }
        return Array(found.sorted { ($0.saved, $1.name) > ($1.saved, $0.name) }.prefix(Self.mostFiles))
    }

    /// Nil for a folder, and for a link that leads out of the employee's folder.
    private static func file(_ name: String, in root: URL) -> Found? {
        let url = root.appending(path: name), real = url.resolvingSymlinksInPath()
        guard real.path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
            let values = try? real.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
            values.isRegularFile == true
        else { return nil }
        return Found(name: name, url: real, root: root, saved: values.contentModificationDate ?? .distantPast)
    }

    private func preview(_ file: Found) -> WatchView.Preview {
        let kind = file.url.pathExtension.lowercased()
        switch kind {
        case "html", "htm": return .web(file.url, within: file.root)
        case "png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "svg", "icns": return .image(file.url)
        case "pdf": return .pdf(file.url)
        default: break
        }
        guard let text = text(of: file.url) else { return .quickLook(file.url) }
        switch kind {
        case "md", "markdown": return .markdown(text)
        case "csv": return .table(CSV.rows(text, separator: ","))
        case "tsv": return .table(CSV.rows(text, separator: "\t"))
        default: return .text(text)
        }
    }

    private func text(of url: URL) -> String? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? .max
        guard size <= Self.largestText, let data = try? Data(contentsOf: url), !data.prefix(8000).contains(0),
            let text = String(bytes: data, encoding: .utf8)
        else { return nil }
        return redactor.redact(text)
    }

    private func changes(_ file: Found, _ preview: WatchView.Preview, _ target: WatchTarget) -> [DiffLine] {
        guard !file.isDocument, let repo = target.repo, let worktree = target.worktree else { return [] }
        switch preview {
        case .image, .pdf, .quickLook: return []
        default: break
        }
        if file.isNew { return DiffLine.new(text(of: file.url) ?? "") }
        return ((try? git.liveDiff(repo, worktree: worktree, file: file.name)) ?? []).map { line in
            var line = line
            line.text = redactor.redact(line.text)
            return line
        }
    }
}

/// Comma-separated values, with quoted fields.
enum CSV {
    static let mostRows = 2000

    static func rows(_ text: String, separator: Character) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", isQuoted = false
        var rest = text.replacingOccurrences(of: "\r\n", with: "\n")[...]
        func end() {
            row.append(field)
            field = ""
        }
        while let next = rest.popFirst(), rows.count < mostRows {
            if isQuoted {
                if next != "\"" {
                    field.append(next)
                } else if rest.first == "\"" {
                    field.append("\"")
                    rest.removeFirst()
                } else {
                    isQuoted = false
                }
            } else if next == "\"" {
                isQuoted = true
            } else if next == separator {
                end()
            } else if next == "\n" {
                end()
                rows.append(row)
                row = []
            } else {
                field.append(next)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            end()
            rows.append(row)
        }
        return rows
    }
}

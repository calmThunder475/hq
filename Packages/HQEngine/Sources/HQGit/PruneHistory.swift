import Foundation
import HQModel

extension HQGit {
    /// Moves a closed goal's history to the Trash as one folder: `records.json`, the bundles, what was unpacked from them
    /// for Replay, and the given logs and notes. Its files in `~/HQ/work` stay. If this stops halfway, the next try picks
    /// up the same folder.
    public func trashHistory(of goal: String, records: Data, files: [URL]) throws {
        let folder = paths.history.appending(path: "Old history of \(goal)", directoryHint: .isDirectory)
        let manager = FileManager.default
        var moving = files + [paths.history.appending(path: "unpacked/\(goal).git", directoryHint: .isDirectory)]
        let names = (try? manager.contentsOfDirectory(atPath: paths.history.path)) ?? []
        moving += names.filter { Self.isBundle($0, of: goal) }.map { paths.history.appending(path: $0) }
        for url in moving + [folder] { try guardian.require(url) }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try records.write(to: folder.appending(path: "records.json"), options: .atomic)
        for url in moving where manager.fileExists(atPath: url.path) {
            var target = folder.appending(path: url.lastPathComponent), number = 2
            while manager.fileExists(atPath: target.path) {
                target = folder.appending(path: "\(number)-\(url.lastPathComponent)")
                number += 1
            }
            try manager.moveItem(at: url, to: target)
        }
        try trash.trash(folder)
    }

    /// `goal.bundle` or `goal-2.bundle`, never another goal's, such as `goal-2b.bundle`.
    static func isBundle(_ name: String, of goal: String) -> Bool {
        guard name.hasSuffix(".bundle"), name.hasPrefix(goal) else { return false }
        let rest = name.dropFirst(goal.count).dropLast(7)
        return rest.isEmpty || (rest.first == "-" && Int(rest.dropFirst()) != nil)
    }
}

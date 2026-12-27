import Foundation
import HQGit

/// A Trash that moves items into a test's own folder, never the owner's Trash.
public struct TestTrash: Trash {
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    public func trash(_ url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: url, to: folder.appending(path: UUID().uuidString))
    }
}

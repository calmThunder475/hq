import Foundation
import HQModel
import Testing

@testable import HQRuntime

@Suite("One HQ per office")
struct OfficeLockTests {
    @Test func theSecondIsTurnedAwayUntilTheFirstEnds() throws {
        let root = URL(filePath: "/private/tmp/hq-lock-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = HQPaths(dataRoot: root.appending(path: "d"), workRoot: root.appending(path: "w"))
        let other = HQPaths(dataRoot: root.appending(path: "e"), workRoot: root.appending(path: "w"))
        var first: OfficeLock? = try OfficeLock(paths)
        #expect(throws: OfficeLock.Taken.self) { try OfficeLock(paths) }
        _ = try OfficeLock(other)
        #expect(first != nil)
        first = nil
        _ = try OfficeLock(paths)
    }
}

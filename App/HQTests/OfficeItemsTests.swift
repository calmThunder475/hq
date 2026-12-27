import HQBuilding
import SwiftUI
import Testing

@testable import HQ

/// Owner change 18: one switch per item, in groups, and no level anywhere.
@Suite("Office items")
@MainActor
struct OfficeItemsTests {
    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let perks = Set(Perk.allCases).subtracting([.pool, .aquarium])
        _ = try await Picture.draw(
            OfficeItemsPage(perks: perks).content, "office-items", CGSize(width: 760, height: 1360), dark: dark)
    }

    /// The words of every page and card of the app, as they stand in the code.
    @Test func noLevelIsShownAnywhere() throws {
        let app = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../HQ").standardizedFileURL
        let files = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        let old = try Regex(#""[^"]*(Office upgrade|[Ll]evel [1-5\\\\]|Not reached yet|Upgrades)[^"]*""#)
        for case let file as URL in files where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8)
            #expect(code.firstMatch(of: old) == nil, "\(file.lastPathComponent)")
        }
    }
}

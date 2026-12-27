import Foundation
import HQModel
import Testing

/// Every recorded fixture must already be redacted and use the fixed `/Users/hq-owner` layout (plan, M3
/// "Fixture redaction").
@Suite("Fixture redaction")
struct FixtureRedactionTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures")

    static var files: [URL] {
        get throws {
            try FileManager.default.subpathsOfDirectory(atPath: root.path)
                .filter { $0.hasSuffix(".jsonl") || $0.hasSuffix(".json") || $0.hasSuffix(".txt") }.sorted()
                .map { root.appending(path: $0) }
        }
    }

    @Test func theRedactorChangesNoFixture() throws {
        let redactor = Redactor()
        let files = try Self.files
        #expect(files.count > 10)
        for url in files {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(redactor.redact(text) == text, "\(url.lastPathComponent) still holds something key-shaped")
        }
    }

    @Test func fixturesNameNoRealHomeFolder() throws {
        let home = try Regex(#"/Users/(?!hq-owner\b)[A-Za-z0-9._-]+"#)
        for url in try Self.files {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(text.firstMatch(of: home) == nil, "\(url.lastPathComponent) names a real home folder")
        }
    }
}

import Foundation
import Testing

@testable import HQModel

/// Owner change 7: tiers come from the CLI's own model list, never from version names in HQ.
@Suite("Model catalog")
struct ModelCatalogTests {
    static let fixture = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/models/claude-2.1.357.jsonl")

    static func recorded() throws -> ModelCatalog {
        try #require(ModelCatalog.parse(try String(contentsOf: fixture, encoding: .utf8)))
    }

    @Test func theRecordedListSortsIntoTiers() throws {
        let catalog = try Self.recorded()
        #expect(catalog.cliVersion == "2.1.357")
        #expect(catalog.pick(.small)?.value == "haiku")
        #expect(catalog.pick(.medium)?.value == "sonnet")
        #expect(catalog.pick(.large)?.value == "opus", "the CLI's own default, not the dearest model")
        #expect(!catalog.choices.contains { $0.value == "default" })
        #expect(catalog.choices.allSatisfy { catalog.tier(of: $0.value) != nil })
    }

    @Test func onlyTheModelListIsKept() throws {
        let kept = String(bytes: try JSONEncoder().encode(try Self.recorded()), encoding: .utf8) ?? ""
        #expect(!kept.contains("example.invalid"), "the account in the same answer is never stored")
    }

    @Test func aNewAliasIsSortedByItsDescriptionOrLeftToTheOwner() throws {
        var catalog = try Self.recorded()
        catalog.models.append(CLIModel(value: "sparrow", description: "Our quick, lightweight model"))
        catalog.models.append(CLIModel(value: "heron", description: "New"))
        #expect(catalog.tier(of: "sparrow") == .small)
        #expect(catalog.tier(of: "heron") == nil, "HQ doesn't guess")
        #expect(catalog.pick(.small)?.value == "haiku", "the known one is listed first")
        catalog.models.removeAll { $0.value == "haiku" }
        #expect(catalog.pick(.small)?.value == "sparrow")
        catalog.models.removeAll { $0.value == "sparrow" }
        #expect(catalog.pick(.small)?.value == "sonnet", "an empty tier uses the next one up")
    }

    @Test func effortStaysWithinWhatTheModelTakes() {
        let catalog = ModelCatalog(models: [
            CLIModel(value: "opus", supportsEffort: true, supportedEffortLevels: ["low", "medium", "high", "max"]),
            CLIModel(value: "haiku"),
        ])
        #expect(catalog.effort(.xhigh, for: "opus") == .high)
        #expect(catalog.effort(.low, for: "opus") == .low)
        #expect(catalog.effort(.low, for: "haiku") == nil)
    }

    @Test func otherOutputIsNotAList() {
        #expect(ModelCatalog.parse("2.1.353 (Claude Code)\n") == nil)
        #expect(ModelCatalog.parse(#"{"type":"control_response","response":{"response":{"models":[]}}}"#) == nil)
    }
}

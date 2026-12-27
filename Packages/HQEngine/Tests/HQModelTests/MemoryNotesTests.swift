import Foundation
import Testing

@testable import HQModel

@Suite("Memory notes")
struct MemoryNotesTests {
    func notes() -> MemoryNotes {
        MemoryNotes(dataRoot: FileManager.default.temporaryDirectory.appending(path: "hq-notes-\(UUID().uuidString)"))
    }

    @Test func lessonsAreRedactedDeduplicatedAndCapped() throws {
        let notes = notes()
        let file = notes.role("backend-developer")
        try notes.append(
            ["This repo uses pnpm.", "This repo uses pnpm.", "key sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUV here", "  "],
            to: file, title: "Notes", redactor: Redactor())
        let entries = notes.entries(file)
        #expect(entries.count == 2)
        #expect(!entries.joined().contains("sk-ant-api03"))
        try notes.append((1...100).map { "lesson \($0)" }, to: file, title: "Notes", redactor: Redactor())
        #expect(notes.entries(file).count == MemoryNotes.keep)
        #expect(notes.entries(file).last == "lesson 100")
        let section = try #require(notes.section("Yours", file))
        #expect(section.components(separatedBy: "\n- ").count - 1 == MemoryNotes.shown)
    }

    @Test func filesStayInHQsDataFolder() {
        let notes = notes()
        #expect(notes.role("../../etc/passwd").deletingLastPathComponent().path.hasSuffix("/Staff"))
        let one = notes.workspace("/Users/me/Projects/app")
        #expect(one == notes.workspace("/Users/me/Projects/app"))
        #expect(one != notes.workspace("/Users/me/Projects/other"))
        #expect(one.path.hasPrefix(notes.dataRoot.path))
        #expect(notes.section("None", notes.role("nobody")) == nil)
    }
}

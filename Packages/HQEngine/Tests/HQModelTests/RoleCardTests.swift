import Foundation
import Testing

@testable import HQModel

@Suite("Role cards")
struct RoleCardTests {
    static let repoRoot = EngineFiles.root.deletingLastPathComponent().deletingLastPathComponent()
    static var example: String {
        get throws {
            try String(contentsOf: repoRoot.appending(path: "Staff/roles/backend-developer.md"), encoding: .utf8)
        }
    }

    @Test func theFullExampleCardLoads() throws {
        let card = try RoleCardParser.parse(try Self.example, context: RoleCardContext(knownRoles: ["tech-lead"])).get()
        #expect(card.role == "backend-developer")
        #expect(card.department == .engineering)
        #expect(card.permissions == [.worktree, .toolchain])
        #expect(card.tools == ["Read", "Grep", "Glob", "Edit", "Write", "Bash"])
        #expect(card.phases == [.build])
        #expect(card.body.hasPrefix("## Job"))
    }

    @Test func errorsAreReportedPerField() throws {
        var text = try Self.example
        text = text.replacingOccurrences(of: "department: engineering", with: "department: rocketry")
        text = text.replacingOccurrences(of: "permissions: [W, T]", with: "permissions: [W, X]")
        text = text.replacingOccurrences(of: "brain: claude-code", with: "brain: codex")
        text = text.replacingOccurrences(of: "## Fallback checklist", with: "## Something else")
        text = text.replacingOccurrences(of: "accessory: headphones\n", with: "accessory: headphones\ncolour: red\n")
        let failure = try #require(RoleCardParser.parse(text).failureValue)
        #expect(
            Set(failure.issues.map(\.path)) == [
                "front matter.department", "front matter.permissions", "front matter.brain", "front matter.colour",
                "body.Fallback checklist",
            ])
        let brain = try #require(failure.issues.first { $0.path == "front matter.brain" })
        #expect(brain.description.contains("choose the brain in the Staff window"))
    }

    @Test func toolsMayOnlyNarrowThePermissions() throws {
        let text = try Self.example.replacingOccurrences(
            of: "skills: [careful]", with: "skills: [careful]\ntools: [Read, Bash, WebFetch]")
        let failure = try #require(RoleCardParser.parse(text).failureValue)
        #expect(failure.issues.map(\.path) == ["front matter.tools"])
        #expect(failure.issues[0].value == "WebFetch")
        let narrowed = try Self.example.replacingOccurrences(
            of: "skills: [careful]", with: "skills: [careful]\ntools: [Read]")
        #expect(try RoleCardParser.parse(narrowed).get().tools == ["Read"])
    }

    @Test func leadMustBeARole() throws {
        let failure = try #require(
            RoleCardParser.parse(try Self.example, context: RoleCardContext(knownRoles: ["ceo"])).failureValue)
        #expect(failure.issues.map(\.path) == ["front matter.lead"])
    }

    @Test func missingFrontMatterAndFields() throws {
        #expect(RoleCardParser.parse("## Job\nNo front matter").failureValue?.issues.map(\.path) == ["front matter"])
        let failure = try #require(RoleCardParser.parse("---\nrole: x\n---\n").failureValue)
        let paths = Set(failure.issues.map(\.path))
        #expect(paths.contains("front matter.department"))
        #expect(paths.contains("body.Job"))
    }

    @Test func blockListsAndComments() throws {
        let parsed = try FrontMatter.parse("phases:\n  - build\n  - review # two phases\nname: \"A # not a comment\"")
            .get()
        #expect(parsed["phases"] == .list(["build", "review"]))
        #expect(parsed["name"] == .scalar("A # not a comment"))
    }

    @Test func schemaListsTheSameFields() throws {
        let schema = try JSONDecoder().decode(JSONValue.self, from: EngineFiles.data("Schemas/role-card.schema.json"))
        guard case .object(let root) = schema, case .object(let properties)? = root["properties"],
            case .array(let required)? = root["required"]
        else { Issue.record("schema shape"); return }
        #expect(Set(properties.keys) == RoleCardParser.fields)
        #expect(
            Set(required.compactMap { if case .string(let key) = $0 { key } else { nil } })
                == Set(RoleCardParser.requiredFields))
    }
}

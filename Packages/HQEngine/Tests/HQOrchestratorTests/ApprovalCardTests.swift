import Foundation
import HQAdapters
import HQApprovals
import HQModel
import HQStore
import Testing

@testable import HQOrchestrator

/// The two issues the live check on 23 December found: file cards without a path, and valid writes held.
@Suite("Approval cards and paths")
struct ApprovalCardTests {
    let world: World
    let gate: OwnerGate

    init() throws {
        world = try World()
        gate = OwnerGate(store: world.store, redactor: world.store.redactor)
    }

    func open(_ worktree: URL) async {
        gate.register(
            RunScope(
                goal: "g1", task: "t1", employee: "backend-developer", tools: OrchestratorConfig.workTools,
                worktree: worktree, listenerFolder: world.paths.run))
        await gate.sessionStarted(goal: "g1", task: "t1", sessionID: "s1")
    }

    func ask(_ tool: String, _ input: JSONValue) async -> Decision {
        await gate.decide(DecisionRequest(goal: "g1", task: "t1", sessionID: "s1", tool: tool, input: input))
    }

    func card(_ tool: String, _ input: JSONValue) async throws -> ApprovalRecord {
        guard case .hold(let id) = await ask(tool, input) else {
            throw OrchestratorError.unknownApproval("\(tool) wasn't held")
        }
        return try #require(try world.store.read { try ApprovalRecord.fetchOne($0, key: id) })
    }

    @Test func fileCardsShowTheExactPathAndAPreview() async throws {
        await open(world.paths.worktrees.appending(path: "g1/t1"))
        let long = "/opt/hq-elsewhere/" + String(repeating: "folder/", count: 40) + "notes.txt"
        let body = (1...20).map { "line \($0)" }.joined(separator: "\n") + "\n"
        let write = try await card("Write", ["file_path": .string(long), "content": .string(body)])
        #expect(write.summary == long, "the whole path, however long")
        #expect(write.preview?.hasPrefix("+ line 1\n+ line 2\n") == true)
        #expect(write.preview?.hasSuffix("+ line 12\n… 8 more lines") == true)

        let edit = try await card(
            "Edit", ["file_path": "/opt/hq-elsewhere/../a.txt", "old_string": "red", "new_string": "blue\ngreen"])
        #expect(edit.summary == "/opt/a.txt")
        #expect(edit.preview == "− red\n+ blue\n+ green")

        let glob = try await card("Glob", ["path": "/opt/hq-elsewhere", "pattern": "**/*.js"])
        #expect(glob.summary == "/opt/hq-elsewhere")
        #expect(glob.preview == "Looks for: **/*.js")

        let bash = try await card("Bash", ["command": "npm install left-pad"])
        #expect(bash.summary == "npm install left-pad")
        #expect(bash.preview == nil)
    }

    @Test func aCardHidesSecretsAndCannotBeFaked() async throws {
        await open(world.paths.worktrees.appending(path: "g1/t1"))
        let key = "sk-ant-api03-" + String(repeating: "a1B2", count: 20)
        let held = try await card(
            "Write", ["file_path": "/opt/a\nAllowed: b.txt", "content": .string("key = \(key)\u{202E}")])
        #expect(!held.summary.contains("\n"))
        #expect(held.preview?.contains(key) == false)
        #expect(held.preview?.contains("\u{202E}") == false)
    }

    @Test(arguments: ["/private/tmp", "/tmp", "/private/var/tmp", "/var/tmp", NSTemporaryDirectory()])
    func aNewFileInTheWorktreeIsNeverHeld(_ base: String) async throws {
        let root = URL(filePath: base).appending(path: "hq-paths-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: root) }
        let worktree = root.appending(path: "w/t1")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        await open(worktree)
        // As the CLI may spell it: with or without /private, existing folder or not.
        let real = CanonicalPath.resolve(worktree.path)
        let spellings = [worktree.path, real, real.replacingOccurrences(of: "/private/", with: "/")]
        for spelling in spellings {
            for name in ["codeword.txt", "docs/new/plan.md"] {
                #expect(await ask("Write", ["file_path": .string("\(spelling)/\(name)"), "content": "x"]) == .allow)
            }
            #expect(await ask("Bash", ["command": .string("touch \(spelling)/new.txt")]) == .allow)
        }
        #expect(await ask("Write", ["file_path": "sign.txt", "content": "x"]) == .allow)
        let card = try await card("Write", ["file_path": .string("\(real)/../t2/a.txt"), "content": "x"])
        #expect(card.summary.hasSuffix("w/t2/a.txt"), "a neighbour's worktree is still outside")
    }

    @Test func aLinkOutOfTheWorktreeIsHeldAndSaysWhereItGoes() async throws {
        let root = URL(filePath: "/private/tmp/hq-links-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: root) }
        let worktree = root.appending(path: "t1")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        // The target doesn't exist yet: writing through the link would create it.
        try FileManager.default.createSymbolicLink(
            atPath: worktree.path + "/out.txt", withDestinationPath: root.path + "/outside.txt")
        await open(worktree)
        let held = try await card("Write", ["file_path": "out.txt", "content": "x"])
        #expect(held.summary.hasSuffix("/t1/out.txt → \(root.path)/outside.txt"), "\(held.summary)")
    }
}

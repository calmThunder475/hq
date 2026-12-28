import Foundation
import HQModel
import Testing

@testable import HQApprovals

@Suite("Calls that name a left-out file")
struct LeftOutFilesTests {
    let base = FileManager.default.temporaryDirectory.appending(path: "hq-left-\(UUID().uuidString)")

    func scope(allowed: Set<String> = [], inProject: Bool = true) throws -> RunScope {
        let (worktree, source) = (base.appending(path: "w"), base.appending(path: "owner"))
        for folder in [worktree, source.appending(path: "dist")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("x".utf8).write(to: source.appending(path: "dist/app.js"))
        var scope = RunScope(
            goal: "g1", task: "t1", employee: "tech-lead", tools: ["Read", "Write", "Bash", "Glob", "Grep"],
            worktree: worktree)
        if inProject { (scope.leftOut, scope.source, scope.allowedFiles) = (LeftOut(), source, allowed) }
        return scope
    }

    func outcome(_ tool: String, _ input: JSONValue, _ scope: RunScope) -> Outcome {
        DecisionEngine.evaluate(
            ToolCall(session: "s", tool: tool, input: input), scope: scope, state: GateState(handshake: true),
            grants: [])
    }

    @Test func aSecretWaitsForTheOwnerWithItsNameAndWhy() throws {
        let scope = try scope()
        let asked = outcome("Read", ["file_path": .string(scope.worktree.path + "/conf/.env")], scope)
        guard case .ask(let rule, let reason, _, let pattern) = asked else { Issue.record("\(asked)"); return }
        #expect(rule == LeftOutFiles.rule && pattern == nil)
        #expect(reason == "HQ left conf/.env out of its copy, because it looks like a file with keys or passwords")
    }

    @Test(arguments: [
        "cat .env", "git show HEAD:.env", "grep KEY 'conf/secrets.json'", "python3 -c \"print(open('.env').read())\"",
        "ls && cat ./sub/id_rsa.pem",
    ]) func anyCommandThatNamesOneStops(command: String) throws {
        let result = outcome("Bash", ["command": .string(command)], try scope())
        #expect(result.rule != "bash-table:auto-allow", "\(result)")
        if case .allow = result { Issue.record("allowed \(command)") }
        if case .ask(_, _, _, let pattern) = result { #expect(pattern == nil) }
    }

    @Test func ordinaryWorkGoesOn() throws {
        let scope = try scope()
        for command in ["grep -rn process.env.PORT src", "grep -rn credentials src", "git log --oneline"] {
            #expect(
                LeftOutFiles.named(
                    by: ToolCall(session: "s", tool: "Bash", input: ["command": .string(command)]), scope: scope
                ).isEmpty)
        }
        let read = outcome("Read", ["file_path": .string(scope.worktree.path + "/README.md")], scope)
        #expect(read == .allow(rule: "path:workspace"))
    }

    @Test func aFileFromABuildFolderCanBeAskedFor() throws {
        let scope = try scope()
        let asked = outcome("Read", ["file_path": .string(scope.worktree.path + "/dist/app.js")], scope)
        #expect(asked.rule == LeftOutFiles.rule)
        let missing = outcome("Read", ["file_path": .string(scope.worktree.path + "/dist/none.js")], scope)
        #expect(missing.rule == "path:workspace", "nothing to ask for")
    }

    @Test func theYesIsForThatFileOnly() throws {
        let scope = try scope(allowed: [".env"])
        #expect(outcome("Read", ["file_path": .string(scope.worktree.path + "/.env")], scope).rule == "path:workspace")
        #expect(
            outcome("Read", ["file_path": .string(scope.worktree.path + "/b/.env")], scope).rule == LeftOutFiles.rule)
    }

    @Test func aRefusalStaysOne() throws {
        let result = outcome("Bash", ["command": "sudo cat .env"], try scope())
        if case .deny = result {} else { Issue.record("\(result)") }
    }

    @Test func goalsInHQsOwnFolderAreAsBefore() throws {
        let scope = try scope(inProject: false)
        #expect(outcome("Read", ["file_path": .string(scope.worktree.path + "/.env")], scope).rule == "path:workspace")
    }
}

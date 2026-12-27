import Foundation
import HQGit
import HQModel
import Testing

@testable import HQAdapters

/// Trial-run finding 5: no child HQ starts may write LLVM coverage (`default.profraw`) into a worktree.
@Suite("Child process environment")
struct ChildEnvironmentTests {
    func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "hq-env-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func aSpawnedGroupLeaderGetsTheProfileSentToDevNull() async throws {
        let directory = try folder()
        let output = directory.appending(path: "out.txt")
        for environment in [nil, ["PATH": "/usr/bin:/bin", ChildEnvironment.profileKey: "default.profraw"]] {
            try? FileManager.default.removeItem(at: output)
            let identity = try ProcessGroup.spawn(
                "/bin/sh", arguments: ["-c", "printf %s \"$LLVM_PROFILE_FILE\"; sleep 0.1"], directory: directory,
                output: output, environment: environment)
            var status: Int32 = 0
            waitpid(identity.pid, &status, 0)
            #expect(try String(contentsOf: output, encoding: .utf8) == "/dev/null")
        }
    }

    @Test func gitAndOtherSubprocessesGetItToo() throws {
        let result = try Subprocess.run(
            URL(filePath: "/bin/sh"), arguments: ["-c", "printf %s \"$LLVM_PROFILE_FILE\""],
            environment: ["PATH": "/usr/bin:/bin"], directory: try folder())
        #expect(String(bytes: result.stdout, encoding: .utf8) == "/dev/null")
        #expect(ChildEnvironment.inherited[ChildEnvironment.profileKey] == "/dev/null")
    }
}

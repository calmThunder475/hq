import Foundation
import HQModel
import Testing

@testable import HQCanary

@Suite("Model probe")
struct ModelProbeTests {
    /// The CLI gets the handshake request and no prompt, in a folder that isn't a project.
    @Test func theProbeAsksForTheListAndSendsNoPrompt() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-probe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appending(path: "claude")
        let answer = #"{"type":"control_response","response":{"response":{"models":[{"value":"haiku"}]}}}"#
        try """
        #!/bin/sh
        cat > '\(folder.path)/stdin'; pwd > '\(folder.path)/cwd'; echo "$*" > '\(folder.path)/args'
        echo '\(answer)'
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        #expect(ModelProbe.read(script)?.models.map(\.value) == ["haiku"])
        func file(_ name: String) throws -> String {
            try String(contentsOf: folder.appending(path: name), encoding: .utf8)
        }
        #expect(try file("stdin") == ModelProbe.request + "\n", "one control request, no user message")
        #expect(try file("cwd").contains("hq-models-"))
        #expect(!(try file("args").contains("dangerously")))
    }

    @Test func aCLIThatAnswersSomethingElseGivesNoList() {
        #expect(ModelProbe.read(URL(filePath: "/bin/echo")) == nil)
        #expect(ModelProbe.read(URL(filePath: "/usr/bin/false")) == nil)
    }
}

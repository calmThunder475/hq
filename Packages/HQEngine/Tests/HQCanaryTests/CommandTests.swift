import Foundation
import Testing

@testable import HQCanary

/// Short commands with a deadline, and that a busy office can't make one look as if it hung.
@Suite("Short commands")
struct CommandTests {
    @Test func outputInputAndFailure() throws {
        #expect(Command.output("/bin/echo", ["hello"]) == "hello\n")
        #expect(Command.output("/usr/bin/false", []) == nil && Command.output("/nowhere", []) == nil)
        let file = URL(filePath: "/private/tmp/hq-in-\(UUID().uuidString)")
        try "typed".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(Command.run("/bin/cat", [], timeout: 5, input: file) == "typed")
    }

    @Test(.timeLimit(.minutes(1))) func aHangingCommandIsStoppedEvenIfItIgnoresTheFirstSignal() {
        let start = ContinuousClock.now
        #expect(Command.run("/bin/sleep", ["30"], timeout: 0.2) == nil)
        #expect(Command.run("/bin/sh", ["-c", "trap '' TERM; while :; do :; done"], timeout: 0.2) == nil)
        #expect(ContinuousClock.now - start < .seconds(20))
    }

    /// Every thread of the pool waits for a command at once.
    @Test(.timeLimit(.minutes(1))) func manyAtOnceAllAnswer() async {
        let answers = await withTaskGroup(of: String?.self) { group in
            for index in 0..<60 {
                group.addTask { Command.run("/bin/sh", ["-c", "sleep 0.1; echo \(index)"], timeout: 10) }
            }
            return await group.reduce(into: Set<String?>()) { $0.insert($1) }
        }
        #expect(answers.count == 60 && !answers.contains(nil))
    }
}

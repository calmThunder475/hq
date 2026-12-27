import Foundation
import HQModel
import HQTestSupport
import Synchronization
import Testing

@testable import HQRuntime

@Suite("A newer gstack")
struct GstackUpdateTests {
    @Test func onceAWeekACardAndNothingChangesWithoutAYes() async throws {
        let clock = TestClock()
        let asked = Mutex(0)
        let upgraded = Mutex(0)
        let rig = try OfficeRig(configure: { setup in
            setup.clock = clock
            let folder = setup.home.appending(path: ".claude/skills/gstack", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? "1.9.0".write(to: folder.appending(path: "VERSION"), atomically: true, encoding: .utf8)
            setup.gstack.latest = {
                asked.withLock { $0 += 1 }
                return "1.10.0"
            }
            setup.gstack.upgrade = { folder in
                upgraded.withLock { $0 += 1 }
                try? "1.10.0".write(to: folder.appending(path: "VERSION"), atomically: true, encoding: .utf8)
                return nil
            }
        })
        let office = rig.office
        try await office.checkGstack()
        try await office.checkGstack()
        #expect(asked.withLock { $0 } == 1)
        let card = try #require(try await office.questions().first)
        #expect(card.heading == "There is a newer gstack" && card.about == "The office")
        #expect(card.options == ["Upgrade gstack", "Not now"])
        try await office.answer(question: card.id, "Not now")
        clock.advance(by: .seconds(8 * 24 * 3600))
        try await office.checkGstack()
        #expect(asked.withLock { $0 } == 2)
        #expect(try await office.questions().isEmpty, "no is the last word on this version")
        #expect(upgraded.withLock { $0 } == 0)
        await office.upgradeGstack()
        #expect(await office.gstackNotice?.text.hasPrefix("gstack is now 1.10.0") == true)
        #expect(await office.checks.first { $0.kind == .gstack }?.detail == "version 1.10.0")
        await rig.tearDown()
    }

    @Test func versionsCompareAsNumbers() {
        #expect(GstackUpdates.isNewer("1.113.1.0", than: "1.99.0.0"))
        #expect(!GstackUpdates.isNewer("1.113.1.0", than: "1.113.1.0"))
    }
}

import AppKit
import Foundation
import HQRuntime
import Testing

@testable import HQ

/// Signs of the owner and the Mac, and the Mac kept awake during work.
@Suite("Presence")
@MainActor
struct PresenceTests {
    final class Script: PresenceSource {
        var sign: ((PresenceSign) -> Void)?
        func start(_ onSign: @escaping @MainActor (PresenceSign) -> Void) { sign = onSign }
    }

    @Test func aSignEndsTheTimeAway() {
        let model = AppModel(), script = Script()
        model.watchPresence(script)
        let morning = Date().addingTimeInterval(8 * 3600)
        model.see(.input, at: morning)
        let soon = model.away.watch.ownerIsHere(at: morning.addingTimeInterval(60))
        #expect(soon == nil, "the sign was noted")
        model.away.workedWhenMacSlept = true
        script.sign?(.macWakes)
        #expect(model.away.sleptAtWork && !model.away.workedWhenMacSlept)
        script.sign?(.macSleeps)
        #expect(!model.away.workedWhenMacSlept, "nobody worked")
    }

    @Test func theMacSaysWhenItSleepsAndWakes() {
        var signs: [PresenceSign] = []
        let presence = MacPresence()
        presence.start { signs.append($0) }
        let center = NSWorkspace.shared.notificationCenter
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        #expect(signs == [.macSleeps, .macWakes])
    }

    @Test func theMacStaysAwakeOnlyDuringWork() {
        let awake = KeepAwake()
        awake.set(true)
        awake.set(true)
        #expect(awake.isOn)
        awake.set(false)
        #expect(!awake.isOn)
    }
}

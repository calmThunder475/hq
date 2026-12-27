import AppKit
import HQModel
import HQRuntime
import IOKit.pwr_mgt

/// What macOS tells about the owner and the Mac: only that something happened, never what was typed or where.
@MainActor
final class MacPresence: PresenceSource {
    private var observers: [Any] = []

    func start(_ onSign: @escaping @MainActor (PresenceSign) -> Void) {
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ sign: PresenceSign) {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { onSign(sign) }
                })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        watch(.default, NSApplication.didBecomeActiveNotification, .back)
        watch(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"), .back)
        watch(workspace, NSWorkspace.willSleepNotification, .macSleeps)
        watch(workspace, NSWorkspace.didWakeNotification, .macWakes)
        let input: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: input,
            handler: { event in
                MainActor.assumeIsolated { onSign(.input) }
                return event
            })
        {
            observers.append(monitor)
        }
    }
}

/// Keeps the Mac from idle sleep while someone works. A closed lid without another display still sleeps.
@MainActor
final class KeepAwake {
    private var assertion: IOPMAssertionID?
    var isOn: Bool { assertion != nil }

    func set(_ isWorking: Bool) {
        guard isWorking != isOn else { return }
        if let held = assertion {
            IOPMAssertionRelease(held)
            assertion = nil
            return
        }
        var new = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "HQ: employees are working" as CFString, &new)
        if result == kIOReturnSuccess { assertion = new }
    }
}

/// The digest's side of the model.
@MainActor
final class Away {
    var watch = AwayWatch(since: Date())
    var workedWhenMacSlept = false
    /// The Mac slept during work, and no digest has said so.
    var sleptAtWork = false
    var wasNight = false
}

extension AppModel {
    func watchPresence(_ source: any PresenceSource) {
        away.watch = AwayWatch(since: Date())
        source.start { [weak self] sign in self?.see(sign) }
    }

    func see(_ sign: PresenceSign, at now: Date = Date()) {
        switch sign {
        case .input, .back: tell(away.watch.ownerIsHere(at: now))
        case .macSleeps: away.workedWhenMacSlept = snapshot.working > 0
        case .macWakes:
            if away.workedWhenMacSlept { away.sleptAtWork = true }
            away.workedWhenMacSlept = false
            tell(away.watch.moment(at: now))
        }
    }

    /// Looks once every pull whether the night shift has just ended.
    func checkNight(_ office: Office, at now: Date = Date()) {
        let isNight = office.nightShift.night(at: now, .current) != nil
        if away.wasNight, !isNight { tell(away.watch.moment(at: now)) }
        away.wasNight = isNight
    }

    private func tell(_ period: DateInterval?) {
        guard let period, let office else { return }
        let slept = away.sleptAtWork
        away.sleptAtWork = false
        Task {
            guard let digest = try? await office.digest(since: period.start, until: period.end, sleptAtWork: slept)
            else { return away.watch.nothingToTell(period) }
            if notifier.allowed { notifier.post(digest) } else { notice = "\(Digest.title): \(digest.body)" }
        }
    }

    /// The digest was clicked: the Inbox when something waits there, else the Reports.
    func openDigest() {
        section = snapshot.items.contains { $0.kind != .report } ? .inbox : .reports
    }
}

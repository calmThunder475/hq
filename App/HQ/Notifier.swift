import AppKit
import Foundation
import HQOrchestrator
import HQRuntime
@preconcurrency import UserNotifications

/// Approval notifications (plan, M3): title "Backend developer wants to run a command", the command as the body,
/// and Allow once / Deny. Allow needs the Mac unlocked (`.authenticationRequired`); "Always for this employee" is
/// never a notification action. An answer goes through the same entry point as the Inbox, and one given while HQ
/// wasn't running launches HQ and is queued until the office is open.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let category = "hq.approval"
    static let waiting = "hq.waiting"
    static let show = "hq.show"
    nonisolated static let digest = "hq.digest"
    static let allowOnce = "hq.allow-once"
    static let deny = "hq.deny"

    var onAnswer: ((String, ApprovalAnswer) -> Void)?
    var onDigest: (() -> Void)?
    /// The card a notification is about.
    var onShow: ((String) -> Void)?
    /// False when the owner turned notifications off; approvals stay in the Inbox and the menu bar.
    private(set) var allowed = true
    private var active = false
    private var told: Set<String> = []

    /// Set as early as possible (the app delegate), so an action that launched HQ isn't lost.
    func becomeDelegate() {
        UNUserNotificationCenter.current().delegate = self
    }

    func setUp() {
        active = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let allow = UNNotificationAction(
            identifier: Self.allowOnce, title: "Allow once", options: [.authenticationRequired])
        let deny = UNNotificationAction(identifier: Self.deny, title: "Deny", options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [allow, deny], intentIdentifiers: []),
            UNNotificationCategory(
                identifier: Self.waiting,
                actions: [UNNotificationAction(identifier: Self.show, title: "Show in HQ", options: [.foreground])],
                intentIdentifiers: []),
        ])
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Task { @MainActor in self.allowed = granted }
        }
    }

    func post(_ approval: PendingApproval) {
        guard active, allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = approval.headline
        content.body = approval.summary
        content.categoryIdentifier = Self.category
        content.userInfo = ["approval": approval.id]
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: approval.id, content: content, trigger: nil))
    }

    /// A question, plan, budget or Report that waits: it is answered in HQ, so the only button leads there.
    func post(_ item: OwnerItem) {
        guard active, allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "Waiting for you"
        content.body = MenuBarContent.line(item)
        content.categoryIdentifier = Self.waiting
        content.userInfo = ["item": item.id]
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: item.id, content: content, trigger: nil))
    }

    /// Something the owner should know, once per launch.
    func post(_ notice: OwnerNotice) {
        guard active, allowed, told.insert(notice.id).inserted else { return }
        let content = UNMutableNotificationContent()
        content.title = "HQ needs you"
        content.body = notice.text
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
    }

    /// One for each time the owner was away; the newest takes the place of the one before.
    func post(_ digest: Digest) {
        guard active, allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = Digest.title
        content.body = digest.body
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.digest, content: content, trigger: nil))
    }

    /// A goal was merged. Its sound is the office clock's chime, unless the owner turned that off.
    func postShipped(_ title: String, id: String, chimes: Bool) {
        guard active, allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "Shipped"
        content.body = "\u{201C}\(title)\u{201D} is merged. Its card is on the wall."
        content.sound = chimes ? UNNotificationSound(named: UNNotificationSoundName("Chime.wav")) : nil
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "shipped-\(id)", content: content, trigger: nil))
    }

    /// Answered elsewhere (the Inbox, or another device): the notification goes away.
    func withdraw(_ ids: Set<String>) {
        guard active, !ids.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Array(ids))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let id = response.notification.request.content.userInfo["approval"] as? String
        let item = response.notification.request.content.userInfo["item"] as? String
        let action = response.actionIdentifier
        let isDigest = response.notification.request.identifier == Self.digest
        await MainActor.run {
            if isDigest { onDigest?() }
            if let item, action != UNNotificationDismissActionIdentifier { onShow?(item) }
            guard let id else { return }
            switch action {
            case Self.allowOnce: onAnswer?(id, .allowOnce)
            case Self.deny: onAnswer?(id, .deny)
            default: break  // a plain click opens HQ; the Inbox shows the card
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

extension AppModel {
    /// One notification for each thing that waits; it goes away once the thing is answered.
    func notifyOwner(_ snapshot: OfficeSnapshot) {
        for approval in snapshot.approvals where notified.insert(approval.id).inserted { notifier.post(approval) }
        for item in snapshot.items where item.kind != .heldCall && notified.insert(item.id).inserted {
            // With HQ in front, the Inbox's number says it.
            if !NSApp.isActive { notifier.post(item) }
        }
        let open = Set(snapshot.approvals.map(\.id) + snapshot.items.map(\.id))
        notifier.withdraw(notified.subtracting(open))
        notified.formIntersection(open)
    }
}

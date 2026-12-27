import AppKit
import HQOrchestrator
import HQRuntime
import SwiftUI

/// The icon in the menu bar, with the number of things that wait for the owner. Icons there are one colour, so a
/// problem is a triangle, not DESIGN.md's brick dot (decision 137).
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        HStack {
            if let symbol = Self.symbol(troubled: model.isTroubled, paused: model.snapshot.isPaused) {
                Image(systemName: symbol)
            } else {
                Image(.menuBar)
            }
            if model.waitingCount > 0 { Text("\(model.waitingCount)").monospacedDigit() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("HQ: \(model.statusLine)")
    }

    /// Nil when all is well: then it is HQ's own network house.
    static func symbol(troubled: Bool, paused: Bool) -> String? {
        troubled ? "exclamationmark.triangle" : paused ? "pause.circle" : nil
    }
}

/// The menu: how it goes, what waits with Allow and Deny, and the controls that must work from anywhere.
struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel
    static let mostItems = 8

    private var others: ArraySlice<OwnerItem> {
        model.snapshot.items.filter { $0.kind != .heldCall }
            .prefix(max(0, Self.mostItems - model.snapshot.approvals.count))
    }

    var body: some View {
        Text(model.statusLine)
        if !model.snapshot.items.isEmpty {
            Section("Waiting for you") {
                ForEach(model.snapshot.approvals.prefix(Self.mostItems)) { approval in
                    Menu(approval.headline) {
                        Text(Self.short(approval.summary, 80))
                        Divider()
                        Button("Allow once") { model.answer(approval.id, .allowOnce) }
                        Button("Deny") { model.answer(approval.id, .deny) }
                        Button("Show in the Inbox") { show(approval.id) }
                    }
                }
                ForEach(others) { item in
                    Button(Self.line(item)) { show(item.id) }
                }
                if model.waitingCount > Self.mostItems {
                    Button("Show all \(model.waitingCount) in the Inbox") {
                        model.openWaiting()
                        openHQ()
                    }
                }
            }
        }
        Divider()
        Button("Open HQ", action: openHQ).keyboardShortcut("o")
        Divider()
        if model.snapshot.isPaused { Button("Let everyone carry on") { model.letEveryoneCarryOn() } }
        Button("Pause everyone") { model.pauseEveryone() }
        Button("Emergency stop") { model.emergencyStop() }
            .keyboardShortcut(".", modifiers: [.command, .shift])
        Divider()
        Button("Quit HQ") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func show(_ id: String) {
        guard let item = model.snapshot.items.first(where: { $0.id == id }) else { return }
        model.open(item)
        openHQ()
    }

    private func openHQ() {
        openWindow(id: "main")
        NSApp.activate()
    }

    /// "Plan to approve: Coffee shop website".
    static func line(_ item: OwnerItem) -> String {
        let kind =
            switch item.kind {
            case .heldCall: "Approval"
            case .question: "Question"
            case .plan: "Plan to approve"
            case .budget: "Budget used up"
            case .report: "Report"
            case .training: ""
            }
        return kind.isEmpty ? item.title : "\(kind): \(short(item.title, 60))"
    }

    /// The first line, cut to fit a menu.
    static func short(_ text: String, _ length: Int) -> String {
        let line = text.components(separatedBy: "\n").first ?? text
        return line.count > length || line.count < text.count ? line.prefix(length) + "…" : line
    }
}

extension AppModel {
    var isTroubled: Bool { hasPausingBanner || launchProblem != nil }

    func letEveryoneCarryOn() {
        act("They couldn't carry on", done: "Everyone carries on.") { try await $0.letEveryoneCarryOn() }
    }
}

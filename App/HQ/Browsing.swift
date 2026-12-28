import HQRuntime
import SwiftUI

/// What the main window shows: a page, and on the Task board and in Reports perhaps one goal only.
struct Place: Hashable {
    var page = SidebarItem.office
    var goal: String?
}

/// Where the owner has been, for ⌘[ and ⌘].
struct Trail {
    private(set) var past: [Place] = []
    private(set) var next: [Place] = []
    static let longest = 50

    mutating func left(_ place: Place) {
        past = (past + [place]).suffix(Self.longest)
        next = []
    }

    mutating func back(from place: Place) -> Place? {
        guard let target = past.popLast() else { return nil }
        next.append(place)
        return target
    }

    mutating func forward(from place: Place) -> Place? {
        guard let target = next.popLast() else { return nil }
        past.append(place)
        return target
    }
}

extension AppModel {
    /// The page on screen; the sidebar, the View menu and ⌘1 to ⌘8 set it. A page opens with every goal.
    var section: SidebarItem {
        get { place.page }
        set { go(Place(page: newValue)) }
    }

    func go(_ target: Place) {
        guard target != place else { return }
        trail.left(place)
        place = target
    }

    func goBack() { if let target = trail.back(from: place) { place = target } }
    func goForward() { if let target = trail.forward(from: place) { place = target } }

    /// The goals under way, for the sidebar.
    var activeGoals: [GoalSummary] { goals.filter { !$0.isFinished && $0.state != .discarded } }
    /// The one goal the page is about. A goal that's gone shows all of them again.
    var goalOnPage: GoalSummary? {
        place.goal.flatMap { id in goals.first { $0.id == id && $0.state != .discarded } }
    }

    /// A goal in the sidebar: its Report when Reports is open and it has one, else its tasks.
    func choose(goal: GoalSummary) {
        let inReports = section == .reports && goal.report != nil
        if inReports { reportShown = goal.id }
        go(Place(page: inReports ? .reports : .taskBoard, goal: goal.id))
    }

    /// "Task board · Coffee shop website".
    var windowTitle: String {
        goalOnPage.map { "\(section.rawValue) · \($0.title)" } ?? section.rawValue
    }

    /// The office's status line: the one thing that waits, or the list of them.
    func openWhatWaits() {
        if snapshot.items.count == 1 { open(snapshot.items[0]) } else { openWaiting() }
    }

    /// ⌘I: the owner's own list in the Inbox, not what the CEO decided.
    func openWaiting() {
        inboxShowsCEO = false
        section = .inbox
    }
}

/// The sidebar: the pages, then the goals under way.
struct Sidebar: View {
    let model: AppModel

    /// The chosen goal's row while it has one, else its page's.
    private var chosen: Place {
        let goal = model.goalOnPage.flatMap { goal in model.activeGoals.contains { $0.id == goal.id } ? goal.id : nil }
        return goal.map { Place(page: .taskBoard, goal: $0) } ?? Place(page: model.section)
    }

    var body: some View {
        // A click on empty sidebar space clears a list's selection; the page stays where it was.
        List(selection: Binding(get: { chosen }, set: { choose($0) })) {
            ForEach(SidebarItem.allCases) { item in
                Label(item.rawValue, systemImage: item.symbol)
                    .badge(item == .inbox ? model.waitingCount : 0)
                    .tag(Place(page: item))
            }
            if !model.activeGoals.isEmpty {
                Section("Goals") {
                    ForEach(model.activeGoals) { goal in
                        GoalLabel(goal: goal, waits: model.snapshot.items.contains { $0.goal == goal.id })
                            .tag(Place(page: .taskBoard, goal: goal.id))
                    }
                }
            }
        }
        .accessibilityIdentifier("sidebar")
    }

    private func choose(_ place: Place?) {
        guard let place else { return }
        if let goal = model.goals.first(where: { $0.id == place.goal }) {
            model.choose(goal: goal)
        } else {
            model.section = place.page
        }
    }
}

/// A goal's title with DESIGN.md's mark for how it goes.
struct GoalLabel: View {
    let goal: GoalSummary
    let waits: Bool

    var body: some View {
        Label {
            Text(goal.title).lineLimit(1).truncationMode(.tail)
        } icon: {
            Image(systemName: mark.symbol).foregroundStyle(mark.colour).imageScale(.small)
        }
        .help("\(goal.title): \(goal.stateLine)")
        .accessibilityLabel("\(goal.title), \(goal.stateLine)")
    }

    var mark: (symbol: String, colour: Color) {
        if waits || goal.needsOwner || [.awaitingApproval, .budgetPaused, .readyToMerge].contains(goal.state) {
            return ("exclamationmark.circle.fill", Theme.lamp)
        }
        if goal.state == .failed || goal.stalled { return ("exclamationmark.triangle.fill", Theme.brick) }
        if goal.queued || goal.waitsFor != nil { return ("clock", Theme.textMuted) }
        return ("circle.fill", Theme.accent)
    }
}

/// On the Task board and in Reports while they show one goal.
struct OnlyGoalLine: View {
    let model: AppModel

    var body: some View {
        if let goal = model.goalOnPage {
            HStack(spacing: 8) {
                Text("Only \u{201C}\(goal.title)\u{201D}").font(Theme.label).foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
                Button("Show all goals") { model.section = model.section }.controlSize(.small)
                    .accessibilityIdentifier("show-all-goals")
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            Divider()
        }
    }
}

/// Back, forward, and what must be in the menu bar as well as on a button.
struct BrowseCommands: View {
    let model: AppModel
    let open: () -> Void

    var body: some View {
        Button("Back") { model.goBack() }.keyboardShortcut("[").disabled(model.trail.past.isEmpty)
        Button("Forward") { model.goForward() }.keyboardShortcut("]").disabled(model.trail.next.isEmpty)
        Button("What waits for you") {
            model.openWaiting()
            open()
        }
        .keyboardShortcut("i")
        PauseEveryoneButton(model: model)
    }
}

/// "Pause everyone", or "Let everyone carry on" after it.
struct PauseEveryoneButton: View {
    let model: AppModel

    var body: some View {
        if model.snapshot.isPaused {
            Button("Let everyone carry on", systemImage: "play") { model.letEveryoneCarryOn() }
                .help("The tasks that were paused together go on")
        } else {
            Button("Pause everyone", systemImage: "pause") { model.pauseEveryone() }
                .help("Pause every task. Nothing is lost.")
        }
    }
}

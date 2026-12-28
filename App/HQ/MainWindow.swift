import HQRuntime
import HQScene
import SwiftUI

/// The sidebar sections from the UI specification.
enum SidebarItem: String, CaseIterable, Identifiable {
    case office = "Office"
    case taskBoard = "Task board"
    case projects = "Projects"
    case inbox = "Inbox"
    case reports = "Reports"
    case usage = "Usage"
    case items = "Office items"
    case activity = "Activity"
    case meetings = "Meetings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .office: "building.2"
        case .taskBoard: "list.bullet.rectangle"
        case .projects: "folder"
        case .inbox: "tray"
        case .reports: "doc.text"
        case .usage: "chart.bar"
        case .items: "sofa"
        case .activity: "clock"
        case .meetings: "person.2"
        }
    }

    /// ⌘1 to ⌘8 are what they always were; Projects, which came later, is ⌘9.
    var shortcut: KeyEquivalent {
        if self == .projects { return "9" }
        let others = Self.allCases.filter { $0 != .projects }
        return KeyEquivalent(Character(String((others.firstIndex(of: self) ?? 0) + 1)))
    }
}

/// The View menu: every section with its shortcut, so no state of the sidebar can keep the owner from a page.
struct ViewCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .sidebar) {
            ForEach(SidebarItem.allCases) { item in
                Button(item.rawValue) {
                    model.section = item
                    openWindow(id: "main")
                }
                .keyboardShortcut(item.shortcut)
            }
            Divider()
            Button(model.sidebarShown ? "Hide Sidebar" : "Show Sidebar") {
                withAnimation { model.columns = model.sidebarShown ? .detailOnly : .all }
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
            BrowseCommands(model: model) { openWindow(id: "main") }
            Divider()
            PeopleCommands(model: model)
            OfficeCommands(model: model)
            Divider()
        }
    }
}

/// Who sits at the first desks, and their panel.
struct PeopleCommands: View {
    let model: AppModel
    private var isShown: Bool { model.inspector.isPinned || model.hall.selected != nil }

    var body: some View {
        Button(isShown ? "Hide inspector" : "Show inspector") {
            if isShown {
                model.inspector.isPinned = false
                if model.hall.selected != nil { model.hall.closeCard() }
            } else {
                model.section = .office
                model.inspector.isPinned = true
            }
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        Menu("People") {
            ForEach(Array(model.deskKeys.enumerated()), id: \.element.id) { index, person in
                Button(person.name) { model.choose(person.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
            }
        }
    }
}

/// The office's part of the View menu. V, F, M and B are the hall's own keys, so typing one in a text field never moves it.
struct OfficeCommands: View {
    let model: AppModel
    private var hall: HallModel { model.hall }

    var body: some View {
        Group {
            Menu("Move") {
                Button("Overview") { hall.show(.overview) }
                Button("Fly (F)") { hall.show(.fly) }
                Button("Walk (V)") { hall.show(.walk) }
                Divider()
                Button("Show the controls (?)") { hall.showsHelp = true }
                Button(hall.showsState ? "Hide what the keys do" : "Show what the keys do") {
                    hall.showsState.toggle()
                }
                .keyboardShortcut("m", modifiers: [.command, .option])
            }
            Button("Go to…") { hall.showsGoTo = true }.keyboardShortcut("k")
            Button("Save this view…") { model.nameView() }.keyboardShortcut("d")
            Button(hall.showsMap ? "Hide map (M)" : "Show map (M)") { hall.showsMap.toggle() }
            Button(hall.showsBadges ? "Hide badges (B)" : "Show badges (B)") { hall.toggleBadges() }
            Toggle("Show place names", isOn: Bindable(model).preferences.showsPlaceNames)
            Button("Zoom in") { hall.zoom(1.25) }.keyboardShortcut("+")
            Button("Zoom out") { hall.zoom(0.8) }.keyboardShortcut("-")
            Button("Back to the overview") { hall.goHome() }.keyboardShortcut("0")
        }
        .disabled(model.section != .office || hall.state != .ready)
    }
}

struct MainWindow: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView(columnVisibility: $model.columns) {
            Sidebar(model: model).navigationSplitViewColumnWidth(220)
        } detail: {
            VStack(spacing: 0) {
                MessageStrip(model: model)
                page.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // Trial-run finding 13: a wrapping sentence reports the height it needs at its narrowest as its minimum.
            // Without a minimum of our own, that made the whole split view taller than the window, and pushed the
            // sidebar's rows and the banner itself off the top.
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        }
        .navigationTitle(model.windowTitle)
        .sheet(isPresented: $model.showReadiness) { FirstLaunchSheet(model: model) }
        .sheet(isPresented: $model.showNewGoal) {
            NewGoalSheet(model: model, draft: model.goalDraft).onDisappear { model.goalDraft = nil }
        }
        .sheet(item: $model.projectOffer) { AddProjectSheet(offer: $0, model: model) }
        // A folder dropped anywhere on HQ asks the same as "Add project…".
        .dropDestination(for: URL.self) { urls, _ in
            guard let folder = urls.first(where: \.hasDirectoryPath) else { return false }
            model.look(at: folder)
            return true
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Back", systemImage: "chevron.left") { model.goBack() }
                    .disabled(model.trail.past.isEmpty).help("Back (⌘[)")
                Button("Forward", systemImage: "chevron.right") { model.goForward() }
                    .disabled(model.trail.next.isEmpty).help("Forward (⌘])")
            }
            ToolbarItemGroup {
                PauseEveryoneButton(model: model).accessibilityIdentifier("pause-everyone")
                Button("New goal", systemImage: "plus") { model.showNewGoal = true }
                    .help(
                        model.waitReason.map { "Give the CEO a goal (⌘N). It will wait: \($0)" }
                            ?? "Give the CEO a goal (⌘N)"
                    )
                    .accessibilityIdentifier("new-goal")
            }
        }
    }

    @ViewBuilder private var page: some View {
        switch model.section {
        case .inbox: InboxList(model: model)
        case .taskBoard: GoalList(model: model)
        case .projects: ProjectsPage(model: model)
        case .reports: ReportsView(model: model)
        case .usage: UsageView(model: model)
        case .items: OfficeItemsPage(perks: model.building?.perks ?? []) { model.setItem($0, $1) }
        case .activity: ActivityView(model: model)
        case .meetings: MeetingsView(model: model)
        case .office: OfficeView(model: model)
        }
    }
}

/// Under the toolbar on every page: what went wrong at launch, the banners with their fixes, the self-test's
/// result, and what the last action did.
struct MessageStrip: View {
    let model: AppModel

    var isEmpty: Bool {
        model.banners.isEmpty && model.launchProblem == nil && model.notice == nil && model.selfTest == nil
    }

    var body: some View {
        if !isEmpty {
            VStack(spacing: 8) {
                if let problem = model.launchProblem {
                    InlineMessage(symbol: "exclamationmark.triangle.fill", tint: Theme.brick, meaning: "Problem") {
                        Text(problem).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    } buttons: {
                    }
                }
                ForEach(model.banners) { BannerRow(banner: $0, model: model) }
                if let result = model.selfTest { SelfTestResultRow(result: result) { model.selfTest = nil } }
                if let notice = model.notice {
                    InlineMessage(symbol: "info.circle.fill", tint: Theme.info) {
                        Text(notice).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("notice")
                    } buttons: {
                        Button("Close", systemImage: "xmark") { model.notice = nil }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).controlSize(.small)
                            .help("Close this message")
                            .accessibilityIdentifier("close-notice")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

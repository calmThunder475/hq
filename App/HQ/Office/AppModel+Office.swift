import AppKit
import HQBuilding
import HQRuntime
import HQScene

/// The 3D office: what it is given, and where a click in it leads.
extension AppModel {
    static let hallFolder = Bundle.main.resourceURL?.appending(path: "Hall") ?? Bundle.main.bundleURL

    /// Reads the office's feed after every pull and hands it to the hall.
    func pullOffice(_ office: Office) async {
        scene = (try? await office.scene()) ?? scene
        building = (try? await office.building()) ?? building
        showOffice()
        tellShipped()
        speak()
    }

    func showOffice() {
        guard let building else { return }
        var settings = Stage.Settings()
        settings.reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        settings.celebrates = preferences.celebration
        settings.hours = preferences.hours
        settings.isGentle = preferences.comfort
        settings.pace = preferences.pace
        settings.isInverted = preferences.invertsLook
        settings.showsLanes = preferences.robotLanes
        hall.looksByMouse = preferences.looksByMouse
        if hall.showsPlaces != preferences.showsPlaceNames { hall.showsPlaces = preferences.showsPlaceNames }
        if hall.names != names { hall.names = names }
        hall.show(
            HallModel.News(scene: scene, building: building, settings: settings, boards: boards, owner: ownerSpot))
        let working = ZoneBadge.all(building, doing).map(\.working).reduce(0, +)
        if atWork != working { atWork = working }
    }

    /// The hub's screens: the Task board, Activity and Usage, one large number each.
    var boards: [Board] {
        if let reason = pausedBecause {
            let paused = Board(number: "–", caption: "Work is paused", rows: [reason])
            return [paused, paused, usageBoard]
        }
        let open = scene.jobs
        let tasks = Board(
            number: "\(open.count)", caption: goals.isEmpty ? "No goals yet" : "open tasks",
            rows: open.prefix(building?.perks.contains(.ledWall) == true ? 37 : 6).map(\.title))
        let busy = scene.runs.map { run in
            "\(names[run.worker] ?? Roster[run.worker]?.label ?? run.worker)  \(run.activity.rawValue)"
        }
        let activity = Board(
            number: "\(busy.count)", caption: busy.isEmpty ? "Nothing running" : "working now", rows: busy)
        return [tasks, activity, usageBoard]
    }

    private var usageBoard: Board {
        guard !usageUnreadable else { return Board(number: "?", caption: "Couldn't read usage") }
        let calls = usage.map(\.toolCalls).reduce(0, +)
        return Board(
            number: calls.formatted(.number.notation(.compactName)), caption: "tool calls so far",
            rows: usage.prefix(6).map { "\($0.title)  \($0.toolCalls)" })
    }

    // MARK: Clicks

    /// A parcel opens its card in the Inbox, or the Report it stands for; a card on the wall opens its Report.
    func open(_ hit: Stage.Hit) {
        switch hit {
        case .worker(let id): hall.choose(id)
        case .card(let goal): openReport(goal)
        case .meeting(let id): openMeeting(id)
        case .parcel(let id):
            guard let item = snapshot.items.first(where: { $0.id == id }) else { return }
            open(item)
        }
    }

    func open(_ item: OwnerItem) {
        guard item.kind != .report else { return openReport(item.goal) }
        inboxShowsCEO = false
        inboxFocus = item.id
        section = .inbox
    }

    /// "goal/task": that task's newest meeting.
    func openMeeting(_ id: String) {
        meetings.selected = id
        section = .meetings
        guard let office else { return }
        Task { await meetings.pull(office) }
    }

    /// A double-click on someone: their work, or the meeting they are in.
    func watch(_ worker: String) {
        if let meeting = scene.meetings.first(where: { $0.workers.contains(worker) }) { return openMeeting(meeting.id) }
        inspector.page = .watch
    }

    func openReport(_ goal: String) {
        reportShown = goal
        section = .reports
    }

    func setLook(_ look: Look, for worker: String) {
        guard let office else { return }
        Task {
            do { building = try await office.setLook(look, for: worker) } catch {
                notice = "The look couldn't be changed: \(error)"
            }
            showOffice()
        }
    }

    // MARK: Shipped

    /// One notification for each goal merged while HQ is open; its sound is the clock's chime, so a Focus keeps it quiet.
    private func tellShipped() {
        let now = Set(scene.shipped.map(\.id))
        defer { shippedSeen = now }
        guard let seen = shippedSeen else { return }
        for goal in scene.shipped where !seen.contains(goal.id) {
            notifier.postShipped(goal.title, id: goal.id, chimes: preferences.sound)
        }
    }

    // MARK: The owner's figure

    /// Only while HQ is in front and the owner did something in the last two minutes; nothing about it is kept.
    private var ownerSpot: Spot? {
        guard preferences.ownerFigure, NSApp.isActive, let any = CGEventType(rawValue: ~0),
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any) < 120
        else { return nil }
        if section == .inbox, !snapshot.items.isEmpty { return FloorPlan.ownerAtOutbox }
        if let watched = hall.selected, let desk = building?.desk(of: watched) { return FloorPlan.beside(desk.spot) }
        return FloorPlan.ownerOnBalcony
    }
}

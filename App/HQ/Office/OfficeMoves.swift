import HQBuilding
import HQScene
import SwiftUI

/// What lies over the picture while the owner moves about: the fade, the map, Go to, the lift's floors and the controls.
struct OfficeMoves: View {
    @Bindable var model: AppModel
    private var hall: HallModel { model.hall }

    var body: some View {
        ZStack {
            // Every new picture brings its own veil.
            if hall.picture >= 0, hall.veil > 0 {
                Theme.surface.opacity(hall.veil).allowsHitTesting(false)
            }
            corner(.bottomLeading) { if hall.showsMap { MiniMap(model: model) } }
            corner(.bottom) { caption }
            corner(.topLeading) { if hall.showsState { MoveState(hall: hall) } }
            corner(.top) { if hall.showsGoTo { GoToPanel(model: model) } }
            if hall.showsHelp { MoveHelp(close: { hall.goBack() }) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Whatever opens over the office needs the pointer.
        .onChange(of: covers) { if covers { hall.letGoOfPointer() } }
        .alert("Save this view", isPresented: $model.namesView) {
            TextField("Name", text: $model.viewName)
            Button("Save") { model.saveView(named: model.viewName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You find it again in Go to (⌘K).")
        }
    }

    private var covers: Bool {
        hall.showsGoTo || hall.showsHelp || hall.selected != nil || model.namesView || model.showNewGoal
            || model.showReadiness || !hall.liftStops.isEmpty
    }

    private func corner(_ place: Alignment, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place)
    }

    @ViewBuilder private var caption: some View {
        let stops = hall.liftStops
        if let hint = hall.hint {
            Text(hint).font(Theme.body).modifier(Plate()).allowsHitTesting(false).accessibilityIdentifier("move-hint")
        } else if hall.isPreparing {
            Text("Getting the office ready…").font(Theme.body).modifier(Plate()).allowsHitTesting(false)
                .accessibilityIdentifier("office-preparing")
        } else if hall.capturesPointer, stops.isEmpty {
            Text("Move the mouse to look round. Esc lets go.").font(Theme.label).modifier(Plate())
                .allowsHitTesting(false).accessibilityIdentifier("pointer-hint")
        } else if !stops.isEmpty {
            HStack(spacing: 8) {
                Text("Lift").font(Theme.headline)
                ForEach(stops, id: \.self) { deck in
                    Button(Building.title(of: deck).capitalizedFirst) { hall.ride(to: deck) }
                        .disabled(deck == hall.stage?.camera.deck)
                }
            }
            .modifier(Plate())
            .accessibilityIdentifier("lift-floors")
        } else if let place = hall.aimed {
            Text("**\(place.name)**  Return goes there, Tab goes on").font(Theme.body).modifier(Plate())
                .accessibilityIdentifier("aimed-place")
        } else if hall.view != .overview, !hall.whereabouts.isEmpty {
            Text(hall.whereabouts).font(Theme.label).modifier(Plate()).allowsHitTesting(false)
                .accessibilityIdentifier("whereabouts")
        }
    }

    private struct Plate: ViewModifier {
        func body(content: Content) -> some View {
            content.padding(.horizontal, 12).padding(.vertical, 7)
                .background(Theme.surfaceRaised, in: .rect(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.separator, lineWidth: 1))
        }
    }
}

/// The controls, on one card. It opens by itself the first time the owner flies or walks, and with "?".
struct MoveHelp: View {
    let close: () -> Void

    static let rows: [(keys: String, what: String)] = [
        ("W A S D or arrows", "Move"), ("Shift", "Faster"), ("Q and E", "Down and up, while flying"),
        ("Drag, or click and move", "Look round; Esc lets go of the pointer"),
        ("Two fingers", "Slide while flying, look round on foot"),
        ("Pinch", "Forward and back, while flying"), ("Double-click", "Go there"), ("⌘K", "Go to a place by name"),
        ("Tab, then Return", "Place by place"), ("V and F", "Walk or overview, and fly"), ("M", "Map"),
        ("Space", "Pause or resume the chosen one"),
        ("⌘D", "Save this view"), ("Esc", "Leave a room or stop following, then the overview"), ("⌘0", "The overview"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Moving about in the office").font(Theme.section)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(Self.rows, id: \.keys) { row in
                    GridRow {
                        Text(row.keys).font(Theme.headline)
                        Text(row.what).font(Theme.body).foregroundStyle(Theme.textMuted)
                    }
                }
            }
            Text(
                "Walk into the spiral stair to climb it. Step into the lift to choose a floor. "
                    + "Speed and Comfort are in Settings, Office."
            )
            .font(Theme.label).foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Close", action: close).accessibilityIdentifier("close-help")
            }
        }
        .padding(16)
        .frame(width: 400)
        .background(Theme.surfaceRaised, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .accessibilityIdentifier("move-help")
    }
}

extension AppModel {
    /// Asks for a name for the view that is shown now.
    func nameView() {
        viewName = suggestedViewName
        namesView = true
    }

    /// What the hall tells while the owner moves: the controls once, and the place for VoiceOver.
    func listenToMoves() {
        hall.onMove = { [weak self] _ in
            guard let self, !preferences.knowsMoves else { return }
            preferences.knowsMoves = true
            hall.showsHelp = true
        }
        hall.onArrive = { [weak self] place in
            guard let around = self?.hall.stage?.surroundings else { return }
            AccessibilityNotification.Announcement("\(place). \(around)").post()
        }
        hall.onAim = { place in
            AccessibilityNotification.Announcement("\(place.name). Press Return to go there.").post()
        }
    }
}

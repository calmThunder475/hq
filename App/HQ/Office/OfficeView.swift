import HQBuilding
import HQScene
import SwiftUI

/// The Office page: the hall with its badges and marks, the chosen employee's card, and one bar under it.
struct OfficeView: View {
    let model: AppModel
    private var hall: HallModel { model.hall }
    private var chosen: Worker? { hall.selected.flatMap { model.building?.workers[$0] } }
    private var showsInspector: Bool { chosen != nil || model.inspector.isPinned }
    private func closeInspector() {
        model.inspector.isPinned = false
        if hall.selected != nil { hall.closeCard() }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                picture
                if hall.state == .ready { OfficeMoves(model: model) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            Divider()
            OfficeBar(model: model)
        }
        .inspector(isPresented: Binding(get: { showsInspector }, set: { if !$0 { closeInspector() } })) {
            EmployeeInspector(model: model, worker: chosen).inspectorColumnWidth(min: 270, ideal: 300, max: 420)
        }
        .task(id: model.building == nil) {
            guard model.building != nil else { return }
            hall.onHit = { model.open($0) }
            hall.onWatch = { model.watch($0) }
            hall.onPause = { model.togglePause($0) }
            model.listenToMoves()
            await hall.load(from: AppModel.hallFolder, opensOnBalcony: model.opensOnBalcony)
        }
        .onChange(of: hall.selected) {
            model.showOffice()
            model.inspector.choose(hall.selected)
            guard let office = model.office else { return }
            Task { await model.pullInspector(office) }
        }
    }

    @ViewBuilder private var picture: some View {
        switch hall.state {
        case .loading:
            Text("Opening the office…").font(Theme.body).foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("office-loading")
        case .ready:
            HallView(model: hall)
                .overlay { OfficeOverlay(model: model).accessibilityHidden(true) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("The office")
                .accessibilityValue(model.statusLine)
                .accessibilityChildren { OfficeList(model: model) }
                .accessibilityIdentifier("office")
        case .failed(let reason):
            VStack(alignment: .leading, spacing: 8) {
                Text("The 3D office can't start on this Mac, so here is everyone as a list. (\(reason))")
                    .font(Theme.label).foregroundStyle(Theme.textMuted).padding([.horizontal, .top], 16)
                ScrollView { OfficeList(model: model).padding(16) }
            }
            .accessibilityIdentifier("office-list")
        }
    }
}

/// What is going on in a line, how to move, and the picture's three switches. Everything here is also in the View menu.
struct OfficeBar: View {
    let model: AppModel
    private var hall: HallModel { model.hall }

    /// A quiet office says what to do about it.
    var line: String {
        model.statusLine == OfficeStatus.quiet
            ? "The office is quiet. Press ⌘N to give the CEO a goal." : model.statusLine
    }

    var body: some View {
        HStack(spacing: 12) {
            status
            if !hall.missing.isEmpty {
                Label("\(hall.missing.count) models missing", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.trouble)
                    .help(hall.missing.joined(separator: ", "))
            }
            if model.selfTestNeeded { SelfTestControl(model: model, id: "office-self-test") }
            Spacer(minLength: 16)
            if hall.state == .ready { controls }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    /// With something waiting, the line is a button that opens it.
    @ViewBuilder private var status: some View {
        let words = Text(line).lineLimit(1).truncationMode(.tail)
        if model.waitingCount > 0 {
            Button {
                model.openWhatWaits()
            } label: {
                Label {
                    words
                } icon: {
                    NeedsYouSymbol()
                }
            }
            .buttonStyle(.borderless).foregroundStyle(.primary)
            .help("Open what is waiting for you")
            .accessibilityIdentifier("office-status")
        } else {
            words.accessibilityIdentifier("office-status")
        }
    }

    @ViewBuilder private var controls: some View {
        if let levels = model.building?.levels, !levels.isEmpty {
            Picker("Floor", selection: Binding(get: { shownLevel }, set: { hall.showLevel($0) })) {
                Text("Hall").tag(Deck.hall)
                ForEach(levels, id: \.self) { Text("Floor \($0.rawValue)").tag($0) }
            }
            .labelsHidden().fixedSize()
        }
        Picker("Move", selection: Binding(get: { shownView }, set: { move(to: $0) })) {
            Text("Overview").tag(Camera.View.overview)
            Text("Fly").tag(Camera.View.fly)
            Text("Walk").tag(Camera.View.walk)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        .help("See the whole hall, fly through it (F) or walk in it (V). ? shows the controls.")
        .accessibilityIdentifier("office-view")
        ControlGroup {
            Button("Go to", systemImage: "magnifyingglass") { hall.showsGoTo.toggle() }
                .help("Go to a place or a person (⌘K)")
                .accessibilityIdentifier("office-go-to")
            Toggle("Map", systemImage: "map", isOn: Binding(get: { hall.showsMap }, set: { hall.showsMap = $0 }))
                .help(hall.showsMap ? "Hide the map (M)" : "Show the map (M)")
                .accessibilityIdentifier("office-show-map")
            Toggle(
                "Badges", systemImage: "tag", isOn: Binding(get: { hall.showsBadges }, set: { hall.showsBadges = $0 })
            )
            .help(hall.showsBadges ? "Hide the department badges (B)" : "Show the department badges (B)")
            .accessibilityIdentifier("office-badges")
        }
        .labelStyle(.iconOnly).toggleStyle(.button).fixedSize()
    }

    private var shownView: Camera.View {
        _ = hall.picture
        return hall.view
    }
    private func move(to view: Camera.View) {
        hall.show(view)
        hall.takeKeys()
    }
    private var shownLevel: Deck {
        _ = hall.picture
        return hall.stage?.camera.level ?? .hall
    }
}

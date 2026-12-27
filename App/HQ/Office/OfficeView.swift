import HQBuilding
import HQScene
import SwiftUI

/// The Office page: the hall with its badges and marks, the chosen employee's card, and one bar under it.
struct OfficeView: View {
    let model: AppModel
    private var hall: HallModel { model.hall }
    @State private var width: CGFloat = 0

    /// A 1200pt window without its sidebar: from there on the inspector stands beside the office instead of over it.
    static let wide: CGFloat = 980

    private var chosen: Worker? { hall.selected.flatMap { model.building?.workers[$0] } }
    private var showsInspector: Bool { chosen != nil || model.inspector.isPinned }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    picture
                    if hall.state == .ready { OfficeMoves(model: model) }
                    if showsInspector, width < Self.wide {
                        EmployeeInspector(model: model, worker: chosen)
                            .shadow(color: .black.opacity(0.18), radius: 10, x: -3)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                Divider()
                OfficeBar(model: model)
            }
            if showsInspector, width >= Self.wide { EmployeeInspector(model: model, worker: chosen) }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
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
                .overlay { OfficeOverlay(model: model).allowsHitTesting(false).accessibilityHidden(true) }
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

/// What is going on in a line, and the picture's few controls. Everything here is also in the View menu.
struct OfficeBar: View {
    let model: AppModel
    private var hall: HallModel { model.hall }

    /// A quiet office says what to do about it.
    var line: String {
        model.statusLine == OfficeStatus.quiet
            ? "The office is quiet. Press ⌘N to give the CEO a goal." : model.statusLine
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(line).font(Theme.body).lineLimit(1).truncationMode(.tail)
                .accessibilityIdentifier("office-status")
            if !hall.missing.isEmpty {
                Label("\(hall.missing.count) models missing", systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.label).foregroundStyle(Theme.brick)
                    .help(hall.missing.joined(separator: ", "))
            }
            Spacer(minLength: 16)
            if model.selfTestNeeded { SelfTestControl(model: model, id: "office-self-test") }
            Button("Run demo goal") { model.runDemo() }
                .help("A recorded goal with made-up work. It uses no quota.")
            if hall.state == .ready { controls }
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.surface)
    }

    @ViewBuilder private var controls: some View {
        if let levels = model.building?.levels, !levels.isEmpty {
            Picker("Floor", selection: Binding(get: { shownLevel }, set: { hall.showLevel($0) })) {
                Text("Hall").tag(Deck.hall)
                ForEach(levels, id: \.self) { Text("Floor \($0.rawValue)").tag($0) }
            }
            .fixedSize()
        }
        Picker("Move", selection: Binding(get: { shownView }, set: { move(to: $0) })) {
            Text("Overview").tag(Camera.View.overview)
            Text("Fly").tag(Camera.View.fly)
            Text("Walk").tag(Camera.View.walk)
        }
        .pickerStyle(.segmented).fixedSize()
        .help("See the whole hall, fly through it (F) or walk in it (V). ? shows the controls.")
        .accessibilityIdentifier("office-view")
        Button("Go to", systemImage: "location") { hall.showsGoTo.toggle() }
            .help("Every place and person by name (⌘K)")
            .accessibilityIdentifier("office-go-to")
        Button(hall.showsMap ? "Hide map" : "Show map", systemImage: "map") { hall.showsMap.toggle() }
            .help("Where you are in the building (M)")
            .accessibilityIdentifier("office-show-map")
        Button(hall.showsBadges ? "Hide badges" : "Show badges", systemImage: "hexagon") { hall.toggleBadges() }
            .help("The badges beside each department (B). A person's own mark stays.")
            .accessibilityIdentifier("office-badges")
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

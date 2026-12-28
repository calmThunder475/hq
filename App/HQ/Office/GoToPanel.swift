import HQBuilding
import HQScene
import SwiftUI

/// Every place in the building by name, and the owner's saved views (⌘K).
struct GoToPanel: View {
    let model: AppModel
    @State private var search = ""
    @State private var chosen: String?
    @FocusState private var isTyping: Bool
    private var hall: HallModel { model.hall }

    struct Row: Identifiable {
        let id: String, name: String, group: String
        let open: @MainActor () -> Void
        var saved: SavedView?
    }

    static func rows(_ model: AppModel, search: String) -> [Row] {
        let hall = model.hall
        let saved = model.savedViews.map { view in
            Row(
                id: "view-\(view.id)", name: view.name, group: "Saved views", open: { hall.show(view.pose) },
                saved: view)
        }
        let places = hall.destinations.map { place in
            Row(id: place.id, name: place.name, group: place.group.rawValue, open: { hall.go(to: place) })
        }
        let words = search.split(separator: " ")
        // Each heading once, in the order the building first names them.
        let groups = places.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let sorted = groups.flatMap { group in places.filter { $0.group == group } }
        return (saved + sorted).filter { row in words.allSatisfy { row.name.localizedStandardContains($0) } }
    }

    var body: some View {
        let rows = Self.rows(model, search: search)
        let current = rows.first { $0.id == chosen } ?? rows.first
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Go to a place or a person", text: $search)
                    .textFieldStyle(.plain)
                    .focused($isTyping)
                    .onSubmit { current.map(go) }
                    .onKeyPress(.downArrow) { move(1, rows, current) }
                    .onKeyPress(.upArrow) { move(-1, rows, current) }
                    .onExitCommand(perform: close)
                    .accessibilityIdentifier("go-to-search")
            }
            .font(.title2).padding(16)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView.search(text: search).frame(height: 180)
            } else {
                ScrollViewReader { reader in
                    list(rows, current)
                        .onChange(of: chosen) { _, id in id.map { reader.scrollTo($0) } }
                }
            }
        }
        .frame(width: 460)
        .clipShape(.rect(cornerRadius: 24))
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .onAppear { isTyping = true }
        .onChange(of: search) { chosen = nil }
        .accessibilityIdentifier("go-to")
    }

    private func list(_ rows: [Row], _ current: Row?) -> some View {
        let groups = Dictionary(grouping: rows, by: \.group)
        let names = rows.map(\.group).reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        return List(selection: Binding(get: { current?.id }, set: { chosen = $0 })) {
            ForEach(names, id: \.self) { name in
                Section(name) { ForEach(groups[name] ?? []) { line($0) } }
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
        .frame(height: min(360, CGFloat(rows.count * 28 + names.count * 32 + 16)))
    }

    private func line(_ row: Row) -> some View {
        HStack {
            Button {
                go(row)
            } label: {
                Label(row.name, systemImage: Self.symbol(row.group)).foregroundStyle(.primary).frame(
                    maxWidth: .infinity, alignment: .leading
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let saved = row.saved {
                Button("Remove \(saved.name)", systemImage: "xmark") {
                    model.savedViews.removeAll { $0.id == saved.id }
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Remove this saved view")
            }
        }
        .tag(row.id).id(row.id).listRowSeparator(.hidden)
        .accessibilityIdentifier("go-\(row.id)")
    }

    private static func symbol(_ group: String) -> String {
        switch Destination.Group(rawValue: group) {
        case .departments: "building.2"
        case .rooms: "door.left.hand.open"
        case .floors: "square.stack.3d.up"
        case .people: "person"
        case nil: "bookmark"
        }
    }

    private func move(_ step: Int, _ rows: [Row], _ current: Row?) -> KeyPress.Result {
        guard let now = rows.firstIndex(where: { $0.id == current?.id }) else { return .ignored }
        chosen = rows[max(0, min(rows.count - 1, now + step))].id
        return .handled
    }

    private func go(_ row: Row) {
        close()
        row.open()
    }

    private func close() {
        hall.showsGoTo = false
        hall.takeKeys()
    }
}

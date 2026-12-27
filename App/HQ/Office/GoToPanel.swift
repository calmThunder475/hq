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
        return (saved + places).filter { row in words.allSatisfy { row.name.localizedStandardContains($0) } }
    }

    var body: some View {
        let rows = Self.rows(model, search: search)
        let current = rows.first { $0.id == chosen } ?? rows.first
        VStack(spacing: 0) {
            TextField("Go to a place or a person", text: $search)
                .textFieldStyle(.plain).font(Theme.section).padding(12)
                .focused($isTyping)
                .onSubmit { current.map(go) }
                .onKeyPress(.downArrow) { move(1, rows, current) }
                .onKeyPress(.upArrow) { move(-1, rows, current) }
                .onExitCommand(perform: close)
                .accessibilityIdentifier("go-to-search")
            Divider()
            if rows.isEmpty {
                Text("No place with that name.").font(Theme.body).foregroundStyle(Theme.textMuted).padding(16)
            }
            ScrollViewReader { reader in
                ScrollView { list(rows, current) }
                    .onChange(of: chosen) { _, id in id.map { reader.scrollTo($0) } }
            }
            .frame(maxHeight: 340)
        }
        .frame(width: 380)
        .background(Theme.surfaceRaised, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .onAppear { isTyping = true }
        .onChange(of: search) { chosen = nil }
        .accessibilityIdentifier("go-to")
    }

    private func list(_ rows: [Row], _ current: Row?) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index == 0 || rows[index - 1].group != row.group {
                    Text(row.group).font(Theme.label).foregroundStyle(Theme.textMuted)
                        .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                }
                HStack {
                    Button {
                        go(row)
                    } label: {
                        Text(row.name).font(Theme.body).frame(maxWidth: .infinity, alignment: .leading)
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
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(row.id == current?.id ? Theme.fern.opacity(0.16) : .clear)
                .id(row.id)
                .accessibilityIdentifier("go-\(row.id)")
            }
        }
        .padding(.bottom, 8)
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

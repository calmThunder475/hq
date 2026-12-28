import HQRuntime
import SwiftUI

/// Someone's work as it takes shape. Only for looking: nothing here changes the work or uses quota, and the office reads
/// their folder only while this is on screen.
struct WatchPane: View {
    let office: Office?
    let employee: String
    @State private var view: WatchView?
    @State private var isRead = false
    /// The file the owner picked; nil follows the newest.
    @State private var picked: String?

    private struct Subject: Hashable {
        var employee: String
        var file: String?
    }

    var body: some View {
        Group {
            if let view {
                WatchContent(view: view, picked: $picked)
            } else if isRead {
                Text("No work yet. When they start a task, it shows here.")
                    .font(Theme.body).foregroundStyle(Theme.textMuted).multilineTextAlignment(.center).padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .onChange(of: employee) { (view, isRead, picked) = (nil, false, nil) }
        .task(id: Subject(employee: employee, file: picked)) {
            guard let office else { return }
            for await next in office.watch(employee, file: picked) { (view, isRead) = (next, true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-\(employee)")
    }
}

struct WatchContent: View {
    let view: WatchView
    @Binding var picked: String?
    @State private var showsChanges: Bool?
    @State private var asked: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let file = view.file {
                caption(file)
                Divider()
                Group {
                    if changes(file) { DiffView(lines: file.changes) } else { FilePreview(file: file) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            } else {
                Text(view.isRunning ? "No files yet." : "No files changed.")
                    .font(Theme.body).foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !view.sources.isEmpty { sources }
            if !view.terminal.isEmpty { terminal }
        }
        .environment(
            \.openURL,
            OpenURLAction { link in
                asked = link
                return .handled
            }
        )
        .confirmationDialog("Open this page in your browser?", isPresented: isAsking, presenting: asked) { link in
            Button("Open") { NSWorkspace.shared.open(link) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text($0.absoluteString)
        }
    }

    private var isAsking: Binding<Bool> { Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }) }

    /// Code opens on its changes; pages, documents and tables on what they look like.
    private func changes(_ file: WatchView.File) -> Bool {
        guard !file.changes.isEmpty else { return false }
        if let showsChanges { return showsChanges }
        if case .text = file.preview { return true }
        return false
    }

    private func caption(_ file: WatchView.File) -> some View {
        HStack(spacing: 8) {
            Menu {
                Button("Newest file") { picked = nil }
                Divider()
                ForEach(view.files, id: \.self) { name in Button(name) { picked = name } }
            } label: {
                Text(file.name).lineLimit(1).truncationMode(.head)
            }
            .menuStyle(.borderlessButton)
            .help(picked == nil ? "The file they saved last. Pick one to stay with it." : file.name)
            .accessibilityIdentifier("watch-file")
            Text("Saved \(file.saved.formatted(date: .omitted, time: .shortened))")
                .foregroundStyle(Theme.textMuted).fixedSize()
            if !file.changes.isEmpty {
                Picker("Show", selection: Binding(get: { changes(file) }, set: { showsChanges = $0 })) {
                    Image(systemName: "eye").help("How it looks").accessibilityLabel("Preview").tag(false)
                    Image(systemName: "plusminus").help("What changed").accessibilityLabel("Changes").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .accessibilityIdentifier("watch-mode")
            }
        }
        .font(Theme.label).controlSize(.small)
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            Text("Pages they opened").foregroundStyle(Theme.textMuted)
            ForEach(view.sources.suffix(4), id: \.self) { source in
                Button(source) { asked = URL(string: source).flatMap { $0.scheme == "https" ? $0 : nil } }
                    .buttonStyle(.plain).lineLimit(1).truncationMode(.middle).help(source)
            }
        }
        .font(Theme.label)
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var terminal: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(view.terminal) { line in
                    Text(line.text).foregroundStyle(line.kind == .trouble ? Theme.trouble : Theme.ink)
                        .lineLimit(4).textSelection(.enabled)
                }
            }
            .font(Theme.mono).padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(.top, for: .alignment)
        .frame(height: 110)
        .background(Theme.surfaceRaised)
        .overlay(alignment: .top) { Divider() }
        .accessibilityLabel("Commands")
        .accessibilityIdentifier("watch-terminal")
    }
}

/// Up to four people at once, in a window of its own that can go to another display.
struct WatchWall: View {
    static let places = 4
    let model: AppModel
    /// Who the owner put where; an empty place shows whoever works.
    @State private var chosen = [String?](repeating: nil, count: places)

    var body: some View {
        let shown = Self.fill(chosen, working: working)
        Grid(horizontalSpacing: 1, verticalSpacing: 1) {
            ForEach(0..<2, id: \.self) { row in
                GridRow { ForEach(0..<2, id: \.self) { cell(row * 2 + $0, shown) } }
            }
        }
        .background(Theme.separator)
        .accessibilityIdentifier("watch-wall")
    }

    private var working: [String] {
        model.scene.runs.map(\.worker).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// The owner's choices stay; the other places go to whoever works, nobody twice.
    static func fill(_ chosen: [String?], working: [String]) -> [String?] {
        var free = working.filter { !chosen.contains($0) }[...]
        return chosen.map { $0 ?? free.popFirst() }
    }

    private func cell(_ index: Int, _ shown: [String?]) -> some View {
        let worker = shown[index]
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let worker { Face(who: worker) }
                Menu(worker.map(name) ?? "Nobody") {
                    Button("Whoever works") { chosen[index] = nil }
                    Divider()
                    ForEach(people, id: \.id) { person in
                        Button(person.name) { choose(person.id, at: index) }
                    }
                }
                .menuStyle(.borderlessButton).font(Theme.headline).fixedSize()
                .accessibilityIdentifier("wall-\(index)")
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            if let worker {
                WatchPane(office: model.office, employee: InspectorModel.staffID(worker))
            } else {
                Text("Whoever starts work next shows here.").font(Theme.body).foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }

    private func choose(_ worker: String, at index: Int) {
        if let before = chosen.firstIndex(of: worker) { chosen[before] = nil }
        chosen[index] = worker
    }

    private var people: [(id: String, name: String)] {
        (model.building?.workers.values).map { workers in
            workers.map { ($0.id, OfficeWords.name(of: $0, in: model.names)) }.sorted { $0.1 < $1.1 }
        } ?? []
    }
    private func name(_ worker: String) -> String { people.first { $0.id == worker }?.name ?? worker }
}

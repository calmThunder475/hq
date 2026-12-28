import AppKit
import HQRuntime
import SwiftUI

/// Everything they did, newest first, with its Report and documents one click away.
struct InspectorHistory: View {
    let model: AppModel
    private var inspector: InspectorModel { model.inspector }
    private var isFiltered: Bool { !inspector.search.trimmed.isEmpty || inspector.kind != nil }

    private struct Question: Hashable {
        var employee: String?
        var words: String
        var kind: HistoryEntry.Kind?
        /// A finished run is a new row.
        var running: Bool?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                TextField("Search their work", text: Bindable(inspector).search).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("history-search")
                Picker("Kind", selection: Bindable(inspector).kind) {
                    Text("Everything").tag(HistoryEntry.Kind?.none)
                    Divider()
                    ForEach(HistoryEntry.Kind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .labelsHidden().fixedSize()
                .accessibilityIdentifier("history-kind")
            }
            .padding(12)
            Divider()
            if inspector.history.isEmpty {
                Text(isFiltered ? "Nothing matches." : "No work yet. Finished tasks land here.")
                    .font(Theme.body).foregroundStyle(Theme.textMuted).padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityIdentifier("history-empty")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(inspector.history) { entry in
                            HistoryRow(entry: entry, model: model)
                            Divider()
                        }
                        if inspector.hasMore {
                            Button("Show earlier work") { Task { await model.readHistory(more: true) } }
                                .buttonStyle(TextButton()).padding(12)
                        }
                    }
                }
                .accessibilityIdentifier("history")
            }
        }
        .sheet(item: Bindable(inspector).replaying) { entry in
            ReplayView(model: model, entry: entry, employee: inspector.employee ?? "")
        }
        .task(
            id: Question(
                employee: inspector.employee, words: inspector.search, kind: inspector.kind,
                running: inspector.now?.isRunning)
        ) {
            // Not a query for every letter.
            if !inspector.search.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { return }
            await model.readHistory()
        }
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: entry.kind.symbol).foregroundStyle(Theme.textMuted).frame(width: 16)
                    .accessibilityLabel(entry.kind.title)
                Text(entry.title).font(Theme.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !entry.goalTitle.isEmpty, entry.kind != .planning {
                    Text(entry.project.isEmpty ? entry.goalTitle : "\(entry.project) · \(entry.goalTitle)").lineLimit(1)
                }
                Text(facts).monospacedDigit()
                if let passed = entry.passed {
                    Label(
                        passed ? "Passed its last check" : "Didn't pass its last check",
                        systemImage: passed ? "checkmark.circle.fill" : "xmark.circle.fill"
                    )
                    .foregroundStyle(passed ? Theme.textMuted : Theme.trouble)
                }
                links
            }
            .font(Theme.label).foregroundStyle(Theme.textMuted)
            .padding(.leading, 24)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-\(entry.id)")
    }

    @ViewBuilder private var links: some View {
        let canReplay = entry.kind != .meeting && entry.kind != .training
        if canReplay || entry.hasReport || !entry.documents.isEmpty {
            HStack(spacing: 12) {
                if canReplay {
                    Button("Replay") { model.inspector.replaying = entry }
                        .help("Go through it again, step by step, with the files as they were.")
                }
                if entry.hasReport { Button("Report") { model.openReport(entry.goal) } }
                if entry.kind == .meeting {
                    Button("Meeting") { model.openMeeting("\(entry.goal)/\(entry.task)") }
                } else {
                    ForEach(entry.documents.prefix(2), id: \.self) { file in
                        Button(file.lastPathComponent) { NSWorkspace.shared.open(file) }.lineLimit(1)
                    }
                }
            }
            .buttonStyle(TextButton())
        }
    }

    private var facts: String {
        let day = entry.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        let time = Duration.seconds(max(entry.seconds, 1))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
        let tokens = entry.tokens > 0 ? " · \(entry.tokens.formatted(.number.notation(.compactName))) tokens" : ""
        return "\(day) · \(time)\(tokens)"
    }
}

extension HistoryEntry.Kind {
    var title: String {
        switch self {
        case .work: "Tasks"
        case .review: "Reviews"
        case .test: "Tests"
        case .meeting: "Meetings"
        case .planning: "Plans"
        case .training: "Training"
        }
    }
    var symbol: String {
        switch self {
        case .work: "hammer"
        case .review: "eye"
        case .test: "checkmark.shield"
        case .meeting: "person.2"
        case .planning: "flag"
        case .training: "book"
        }
    }
}

import HQGit
import HQRuntime
import SwiftUI

/// Goes through a finished task again, step by step, with what each commit did to the files.
struct ReplayView: View {
    let model: AppModel
    let entry: HistoryEntry
    let employee: String
    @State private var replay: Replay?
    @State private var problem: String?
    @State private var step = 0
    @State private var file: String?
    @State private var lines: [DiffLine] = []
    @Environment(\.dismiss) private var dismiss

    private struct Shown: Hashable {
        var commit: String?
        var file: String?
    }
    /// The last commit made by this step.
    private var commit: TaskCommit? {
        guard let replay else { return nil }
        let count = replay.commitCount(at: step)
        return count > 0 ? replay.commits[count - 1] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.title).font(Theme.section).padding(16)
            Divider()
            if let replay {
                if replay.steps.isEmpty, replay.commits.isEmpty {
                    message("Nothing was kept of this work.")
                } else {
                    HSplitView {
                        steps(replay).frame(minWidth: 260, idealWidth: 340)
                        files(replay).frame(minWidth: 320, maxWidth: .infinity)
                    }
                }
            } else {
                message(problem ?? "Reading…")
            }
            Divider()
            controls
        }
        .frame(minWidth: 760, idealWidth: 960, minHeight: 480, idealHeight: 640)
        .background(Theme.surface)
        .task { await read() }
        .task(id: Shown(commit: commit?.id, file: file)) { await readFile() }
        .accessibilityIdentifier("replay")
    }

    private func message(_ text: String) -> some View {
        Text(text).font(Theme.body).foregroundStyle(Theme.textMuted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func steps(_ replay: Replay) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(replay.steps) { line in
                        Text(line.text).font(line.kind == .said ? Theme.body : Theme.mono)
                            .foregroundStyle(line.kind == .trouble ? Theme.trouble : Theme.ink)
                            .lineLimit(line.id == step ? nil : 2)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                line.id == step ? Theme.accent.opacity(0.14) : .clear, in: .rect(cornerRadius: 4)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture { step = line.id }
                            .accessibilityAddTraits(line.id == step ? [.isButton, .isSelected] : .isButton)
                            .id(line.id)
                    }
                }
                .padding(8)
            }
            .onChange(of: step) { scroll.scrollTo(step) }
        }
    }

    @ViewBuilder private func files(_ replay: Replay) -> some View {
        if let commit {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Saved version \(replay.commitCount(at: step)) of \(replay.commits.count)")
                        .foregroundStyle(Theme.textMuted)
                    Spacer()
                    Picker("File", selection: $file) {
                        ForEach(commit.files, id: \.path) {
                            Text("\($0.path)  \(FilesChanged.count($0))").tag(Optional($0.path))
                        }
                    }
                    .labelsHidden().fixedSize()
                }
                .font(Theme.label).controlSize(.small).padding(8)
                Divider()
                if lines.isEmpty { message("Nothing to show as text.") } else { DiffView(lines: lines) }
            }
        } else {
            message(replay.commits.isEmpty ? "This work changed no files." : "No files saved yet at this step.")
        }
    }

    private var controls: some View {
        let count = replay?.steps.count ?? 0
        return HStack {
            Button("Step back", systemImage: "backward.frame") { step = max(step - 1, 0) }
                .keyboardShortcut(.leftArrow, modifiers: []).disabled(step == 0)
            Button("Next step", systemImage: "forward.frame") { step = min(step + 1, count - 1) }
                .keyboardShortcut(.rightArrow, modifiers: []).disabled(step >= count - 1)
                .accessibilityIdentifier("replay-next")
            if count > 1 {
                Slider(
                    value: Binding(get: { Double(step) }, set: { step = Int($0.rounded()) }), in: 0...Double(count - 1)
                )
                .accessibilityLabel("Step")
                Text("\(step + 1) of \(count)").font(Theme.mono).foregroundStyle(Theme.textMuted)
            }
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .labelStyle(.iconOnly)
        .padding(12)
    }

    private func read() async {
        guard let office = model.office else { return }
        do { replay = try await office.replay(entry, by: employee) } catch {
            problem = "This work couldn't be read: \(error)"
        }
    }

    private func readFile() async {
        guard let commit else { return lines = [] }
        guard let name = commit.files.first(where: { $0.path == file })?.path else {
            lines = []
            file = commit.files.first?.path
            return
        }
        lines = (try? await model.office?.diff(goal: entry.goal, commit: commit.id, file: name)) ?? []
    }
}

import HQGit
import HQModel
import HQOrchestrator
import HQRuntime
import SwiftUI

/// How a goal's work comes into the owner's own project. Nothing there changes before the last button.
struct MergeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let goal: GoalSummary
    let model: AppModel
    @State var look: MergeLook?
    @State private var into = false
    @State private var isBusy = false
    @State var caughtUp: CatchUp?
    @State private var problem: String?
    @State private var conflicts: [String] = []

    private var project: String { goal.project ?? "" }
    private var clashes: [String] { conflicts + (caughtUp?.conflicts ?? []) + (look?.conflicts ?? []) }

    var body: some View {
        AskSheet(title: "Merge into \u{201C}\(project)\u{201D}", words: words, width: 520) {
            if let look {
                if look.access != .work {
                    access(look)
                } else {
                    if look.kind == .git { way(look) }
                    if look.behind > 0 { newer(look) }
                }
                results
            } else if problem == nil {
                Section { ProgressView("Looking at your project…").controlSize(.small) }
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.trouble)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } action: {
            Button(verb) { merge() }.disabled(!canMerge).accessibilityIdentifier("merge-now")
        }
        .task { if look == nil { await read() } }
    }

    private var words: String? {
        look.map {
            let files = $0.files == 1 ? "1 file changes" : "\($0.files) files change"
            return
                "\(files). HQ keeps a copy of every file it replaces, and what it removes goes to the Trash. "
                + "Nothing is pushed or published."
        }
    }

    private var verb: String {
        guard let look, look.kind == .git else { return "Copy into the folder" }
        return into && look.canMergeInto ? "Merge into \(look.branch ?? "")" : "Bring in as a branch"
    }

    private var canMerge: Bool {
        guard let look, !isBusy, look.access == .work else { return false }
        return look.kind == .git ? true : look.conflicts.isEmpty
    }

    private func access(_ look: MergeLook) -> some View {
        Section {
            LabeledContent {
                Button("Allow changes") {
                    run { try await $0.setAccess(project, .work) }
                }
                .accessibilityIdentifier("allow-changes")
            } label: {
                Text("This project is Read only")
                Text("To merge, change it to \u{201C}\(ProjectAccess.work.title(look.kind))\u{201D}.")
            }
        }
    }

    private func way(_ look: MergeLook) -> some View {
        Section {
            Picker("How", selection: $into) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("As a branch of its own")
                    Text("\(look.goalBranch) appears in your project. Your files stay as they are.")
                        .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                .tag(false)
                if look.canMergeInto, let branch = look.branch {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Into \(branch)")
                        Text("The branch you are on now. Your files change right away.")
                            .font(Theme.label).foregroundStyle(Theme.textMuted)
                    }
                    .tag(true)
                }
            }
            .pickerStyle(.radioGroup).accessibilityIdentifier("merge-way")
        } footer: {
            if !look.problems.isEmpty {
                Text("HQ can't merge into your branch now. \(look.problems.joined(separator: " "))")
                    .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func newer(_ look: MergeLook) -> some View {
        Section {
            LabeledContent {
                if isBusy {
                    ProgressView().controlSize(.small).accessibilityLabel("Testing")
                } else {
                    Button("Bring in and test") {
                        run { office in
                            let result = try await office.bringInOwnersCommits(goal.id)
                            await MainActor.run { caughtUp = result }
                        }
                    }
                    .accessibilityIdentifier("bring-in")
                }
            } label: {
                Text(look.behind == 1 ? "You made a commit since" : "You made \(look.behind) commits since")
                Text("HQ can add your newer work to its copy and run the tests again. Your project stays as it is.")
            }
        }
    }

    @ViewBuilder private var results: some View {
        if !clashes.isEmpty {
            Section {
                Text(clashes.joined(separator: "\n")).font(Theme.mono).textSelection(.enabled)
            } header: {
                Text("You both changed these files")
            } footer: {
                Text("Nothing was changed. Bring the work in as a branch and settle them there, or discard the goal.")
                    .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        } else if let caughtUp {
            Section {
                Label(
                    Self.line(caughtUp),
                    systemImage: caughtUp.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .foregroundStyle(caughtUp.failures.isEmpty ? Theme.ink : Theme.trouble)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    nonisolated static func line(_ result: CatchUp) -> String {
        if !result.failures.isEmpty {
            return "Your newer work is in, but this fails now: \(result.failures.joined(separator: ", "))"
        }
        let skipped = result.unchecked.isEmpty ? "" : " Not run: \(result.unchecked.joined(separator: ", "))."
        return result.checks == 0
            ? "Your newer work is in. This goal has no tests to run again.\(skipped)"
            : "Your newer work is in, and the tests pass.\(skipped)"
    }

    private func read() async {
        guard let office = model.office else { return }
        do { look = try await office.mergeLook(goal.id) } catch { problem = "\(error)" }
    }

    /// One step in the sheet, then a fresh look.
    private func run(_ step: @escaping (Office) async throws -> Void) {
        guard let office = model.office else { return }
        (isBusy, problem, conflicts) = (true, nil, [])
        Task {
            do { try await step(office) } catch { problem = "\(error)" }
            await read()
            await model.pull(office)
            isBusy = false
        }
    }

    private func merge() {
        let way: MergeWay = into && look?.canMergeInto == true ? .into(look?.branch ?? "") : .branch
        run { office in
            let result = try await office.merge(goal.id, way: way)
            await MainActor.run { show(result) }
        }
    }

    private func show(_ result: MergeResult) {
        switch result {
        case .merged:
            model.announce("Merged. The files it replaced are in ~/HQ/backups.")
            dismiss()
        case .conflicts(let files): conflicts = files
        case .undone(let message, _): problem = "It stopped partway, so HQ put everything back. \(message)"
        }
    }
}

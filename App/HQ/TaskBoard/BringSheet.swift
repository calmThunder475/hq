import AppKit
import HQRuntime
import SwiftUI

/// The finished work's files, and a copy of them in a folder the owner chooses. Nothing is copied before the last button.
struct BringSheet: View {
    @Environment(\.dismiss) private var dismiss
    let goal: GoalSummary
    let model: AppModel
    @State var work: FinishedWork?
    @State var folder: URL?
    @State private var problem: String?

    private var name: String { Office.folderName(goal.title) }

    var body: some View {
        AskSheet(
            title: "Bring \u{201C}\(goal.title)\u{201D} into your project", words: work.map { words($0.files.count) },
            width: 520
        ) {
            if let work {
                Section("Files") {
                    ScrollView {
                        Text(work.files.joined(separator: "\n")).font(Theme.mono).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 140)
                    .accessibilityLabel("Files")
                    Button("Show the files in Finder") { NSWorkspace.shared.open(work.folder) }
                }
            }
            Section {
                LabeledContent("Copy to") {
                    Button(folder == nil ? "Choose a folder…" : "Change…", action: choose)
                        .accessibilityIdentifier("choose-folder")
                }
                if let folder {
                    Text(folder.appending(path: name).path(percentEncoded: false)).font(Theme.mono)
                        .lineLimit(2).truncationMode(.middle)
                }
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.trouble)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } action: {
            Button("Copy the files") { copy() }
                .disabled(folder == nil || work?.files.isEmpty != false)
                .accessibilityIdentifier("copy-files")
        }
        .task {
            guard work == nil, let office = model.office else { return }
            do { work = try await office.work(of: goal.id) } catch { problem = "HQ can't read its copy: \(error)" }
        }
    }

    private func words(_ count: Int) -> String {
        "HQ copies \(count == 1 ? "this file" : "these \(count) files") into a new folder, \u{201C}\(name)\u{201D}, "
            + "inside the one you choose. Nothing that is there changes, and nothing is committed or merged."
    }

    private func choose() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
        panel.prompt = "Choose"
        if panel.runModal() == .OK { (folder, problem) = (panel.url, nil) }
    }

    private func copy() {
        guard let folder, let office = model.office else { return }
        Task {
            do {
                let copy = try await office.bringWork(of: goal.id, into: folder)
                model.announce("Copied to \(copy.path(percentEncoded: false)).")
                dismiss()
            } catch { problem = "Nothing was copied: \(error)" }
        }
    }
}

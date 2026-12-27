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
        VStack(alignment: .leading, spacing: 12) {
            Text("Bring \u{201C}\(goal.title)\u{201D} into your project").font(Theme.title)
                .fixedSize(horizontal: false, vertical: true)
            if let work {
                Text(words(work.files.count)).font(Theme.body).fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    Text(work.files.joined(separator: "\n")).font(Theme.mono).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
                .frame(height: 160)
                .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
                .accessibilityLabel("Files")
                Button("Show the files in Finder") { NSWorkspace.shared.open(work.folder) }.controlSize(.small)
            }
            HStack(alignment: .firstTextBaseline) {
                Button(folder == nil ? "Choose a folder…" : "Change…", action: choose)
                    .accessibilityIdentifier("choose-folder")
                if let folder {
                    Text(folder.appending(path: name).path(percentEncoded: false)).font(Theme.mono)
                        .lineLimit(2).truncationMode(.middle)
                }
            }
            if let problem {
                Text(problem).font(Theme.body).foregroundStyle(Theme.brick).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Copy the files") { copy() }
                    .mainButton().disabled(folder == nil || work?.files.isEmpty != false)
                    .accessibilityIdentifier("copy-files")
            }
        }
        .padding(20)
        .frame(width: 520)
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

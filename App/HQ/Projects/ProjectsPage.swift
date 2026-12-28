import HQGit
import HQModel
import HQRuntime
import SwiftUI

/// The owner's own projects: the folders they let HQ into, and what HQ understood of each (owner change 23).
struct ProjectsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        if let project = model.projectOnPage {
            HSplitView {
                VStack(spacing: 0) {
                    List(model.projects, selection: Binding(get: { project.name }, set: { model.projectShown = $0 })) {
                        ProjectRow(project: $0).tag($0.name)
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Button("Add project…") { model.chooseProject() }.mainButton()
                            .disabled(model.looksAtFolder).accessibilityIdentifier("add-project")
                        if model.looksAtFolder {
                            ProgressView().controlSize(.small).accessibilityLabel("Looking at the folder")
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                }
                .frame(minWidth: 220, idealWidth: 250, maxWidth: 320)
                ProjectDetail(project: project, model: model).id(project.name)
                    .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityIdentifier("projects")
        } else {
            EmptyPage(
                "Add a project of yours. HQ sees only the folders you pick.", "folder", "Add project…",
                model.chooseProject)
        }
    }
}

struct ProjectRow: View {
    let project: ProjectPage

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(project.name).font(Theme.headline).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 4) {
                ProjectMark(project: project)
                Text(short).lineLimit(1)
            }
            .font(Theme.label).foregroundStyle(Theme.textMuted)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-\(project.name)")
    }

    private var short: String {
        switch project.stage {
        case .reading: "Reading"
        case .waitsForYou: "Waits for you"
        case .ready: project.access.title(project.kind)
        case .changed: "Changed"
        case .failed: "No brief"
        case .gone: "Folder not found"
        }
    }
}

struct ProjectMark: View {
    let project: ProjectPage

    var body: some View {
        Image(systemName: project.symbol).foregroundStyle(colour).imageScale(.small).accessibilityHidden(true)
    }

    private var colour: Color {
        switch project.stage {
        case .reading: Theme.accent
        case .waitsForYou: Theme.lamp
        case .ready: Theme.good
        case .changed: Theme.textMuted
        case .failed, .gone: Theme.brick
        }
    }
}

struct ProjectDetail: View {
    let project: ProjectPage
    let model: AppModel
    @State private var isRemoving = false
    @State var showsFiles = false

    private var canRefresh: Bool { ![.reading, .waitsForYou, .gone].contains(project.stage) }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name).font(Theme.title).accessibilityAddTraits(.isHeader)
                    Text(project.shortPath).font(Theme.mono).foregroundStyle(Theme.textMuted).textSelection(.enabled)
                        .lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 6) {
                        ProjectMark(project: project)
                        Text(project.line).font(Theme.label).foregroundStyle(Theme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Button("New goal…") { model.newGoal(in: project.name) }.disabled(project.stage == .gone)
                        .accessibilityIdentifier("project-goal")
                    Button("Refresh") { model.refreshBrief(project.name) }.disabled(!canRefresh)
                        .help("Your team reads the project again. This uses your Claude plan.")
                    Spacer()
                    Button("Remove…", role: .destructive) { isRemoving = true }
                        .accessibilityIdentifier("remove-project")
                }
            }
            Section {
                AccessPicker(
                    kind: project.kind,
                    access: Binding(get: { project.access }, set: { model.setAccess(project.name, $0) }))
            }
            if let brief = project.brief {
                BriefSections(brief: brief, leftOut: project.leftOut, showsFiles: $showsFiles) {
                    model.newGoal(in: project.name, $0, "Do this next step from the brief: \($0)")
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove \u{201C}\(project.name)\u{201D} from HQ?", isPresented: $isRemoving) {
            Button("Remove project", role: .destructive) { model.removeProject(project.name) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "HQ forgets the folder and its brief. The folder itself stays exactly as it is. Goals there that "
                    + "aren't merged yet can't be merged any more.")
        }
    }
}

/// Read only, or work on a branch: each with what it means for the folder.
struct AccessPicker: View {
    let kind: WorkspaceKind
    @Binding var access: ProjectAccess

    var body: some View {
        Picker(selection: $access) {
            ForEach(ProjectAccess.allCases, id: \.self) { choice in
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.title(kind))
                    Text(choice.words(kind)).font(Theme.label).foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
                .tag(choice)
            }
        } label: {
            Text("Access")
        }
        .pickerStyle(.radioGroup)
        .accessibilityIdentifier("project-access")
    }
}

/// The brief, in the order the owner asks: what it is, where it stands, what comes next. Its files are folded away.
struct BriefSections: View {
    let brief: ProjectBrief
    let leftOut: Int
    @Binding var showsFiles: Bool
    let start: (String) -> Void

    var body: some View {
        Section("What it is") {
            words(brief.what)
            if !brief.stack.isEmpty { LabeledContent("Made with", value: brief.stack.joined(separator: ", ")) }
            if let last = brief.lastWork { LabeledContent("Last work", value: last) }
        }
        if !brief.next.isEmpty {
            Section("Next steps") {
                ForEach(brief.next, id: \.self) { step in
                    HStack(alignment: .firstTextBaseline) {
                        words(step)
                        Spacer(minLength: 12)
                        Button("Start…") { start(step) }.controlSize(.small)
                            .accessibilityLabel("Start a goal: \(step)")
                    }
                }
            }
        }
        list("Half done", brief.halfDone)
        list("Known problems", brief.failingTests.map { "Failing test: \($0)" } + brief.problems)
        list("Finished", brief.finished)
        if !brief.commands.isEmpty {
            Section("Build, run and test") {
                ForEach(brief.commands) { command in
                    LabeledContent(command.name) {
                        Text(command.command).font(Theme.mono).textSelection(.enabled)
                    }
                }
            }
        }
        Section {
            DisclosureGroup("Files read for this brief (\(brief.files.count))", isExpanded: $showsFiles) {
                Text(brief.files.joined(separator: "\n")).font(Theme.mono).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("brief-files")
        } footer: {
            if leftOut > 0 {
                Text(
                    leftOut == 1
                        ? "HQ left out one item: a private file, a build folder or a very big file."
                        : "HQ left out \(leftOut) items: private files, build folders and very big files."
                )
                .font(Theme.label).foregroundStyle(Theme.textMuted)
            }
        }
    }

    private func words(_ text: String) -> some View {
        Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func list(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            Section(title) { ForEach(lines, id: \.self) { words($0) } }
        }
    }
}

/// After the folder was picked and before anything is read: what HQ would see, what it may do, and what it may use.
struct AddProjectSheet: View {
    let offer: ProjectOffer
    let model: AppModel
    @State private var access = ProjectAccess.readOnly
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AskSheet(
            title: "Add \u{201C}\(offer.name)\u{201D}",
            words:
                "Your team reads HQ's own copy and writes you a brief. What they read goes to Claude on your own plan, "
                + "as in Claude Code.",
            width: 520
        ) {
            Section { AccessPicker(kind: offer.look.kind, access: $access) }
            Section {
                LabeledContent("Folder") {
                    Text((offer.folder.path as NSString).abbreviatingWithTildeInPath).font(Theme.mono).lineLimit(1)
                        .truncationMode(.middle)
                }
                LabeledContent("HQ reads", value: Self.reads(offer.look))
                LabeledContent {
                    Text(Self.items(offer.look.leftOut))
                } label: {
                    Text("HQ leaves out")
                    Text("Private files, build folders and very big files")
                }
                LabeledContent {
                    Text("About \(Self.tokens(offer.estimate)) tokens")
                } label: {
                    Text("Estimated usage")
                    Text("HQ stops and asks at \(Self.tokens(OnboardingEstimate.budget(offer.estimate)))")
                }
            }
            if offer.look.uncommitted > 0 { UncommittedNote(count: offer.look.uncommitted) }
        } action: {
            Button("Add project") {
                model.addProject(offer, access: access)
                dismiss()
            }
            .accessibilityIdentifier("add-this-project")
        }
    }

    nonisolated static func reads(_ look: FolderLook) -> String {
        let files = look.files == 1 ? "1 file" : "\(look.files.formatted()) files"
        let size = look.bytes.formatted(.byteCount(style: .file))
        return "\(files), \(size)" + (look.branch.map { ", on \($0)" } ?? "")
    }

    nonisolated static func items(_ count: Int) -> String {
        count == 0 ? "Nothing" : count == 1 ? "1 item" : "\(count) items"
    }

    nonisolated static func tokens(_ count: Int) -> String { count.formatted(.number.notation(.compactName)) }
}

struct UncommittedNote: View {
    let count: Int

    var body: some View {
        Label {
            Text(
                "\(count == 1 ? "1 file has" : "\(count) files have") changes you haven't committed. HQ works from "
                    + "your last commit and never touches them."
            )
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.lamp)
                .accessibilityLabel("Warning")
        }
        .accessibilityIdentifier("uncommitted")
    }
}

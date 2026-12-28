import HQCompany
import HQModel
import HQRuntime
import SwiftUI

/// Discard, which always asks first (trial-run finding 17).
struct DiscardButton: View {
    let goal: GoalSummary
    let model: AppModel
    let id: String
    @State private var asking = false

    var body: some View {
        Button("Discard…", role: .destructive) { asking = true }
            .accessibilityIdentifier(id)
            .discardQuestion(goal, model, isPresented: $asking)
    }
}

extension View {
    /// What Discard asks, wherever it is.
    func discardQuestion(_ goal: GoalSummary, _ model: AppModel, isPresented: Binding<Bool>) -> some View {
        confirmationDialog("Discard \u{201C}\(goal.title)\u{201D}?", isPresented: isPresented) {
            Button("Discard goal", role: .destructive) { model.discard(goal.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "HQ stops any work on it and moves its worktrees to the Trash. A copy of its history stays in "
                    + "~/HQ/history.")
        }
    }
}

struct TaskRow: View {
    let task: TaskSummary
    let line: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(task.id).font(Theme.mono).foregroundStyle(Theme.textMuted).frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(Theme.body)
                Text("\(task.role.replacingOccurrences(of: "-", with: " ")) · \(line)")
                    .font(Theme.label).foregroundStyle(Theme.textMuted)
                if let detail = task.detail, case .blocked = task.state {
                    Text(detail).font(Theme.mono).foregroundStyle(Theme.textMuted).lineLimit(3)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .help(task.modelLine ?? "")
        .accessibilityElement(children: .combine)
        .accessibilityHint(task.modelLine ?? "")
        .accessibilityIdentifier("task-\(task.id)")
    }
}

struct NewGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    @State private var title: String
    @State private var prompt: String
    @State private var project: Project
    /// Files in the project's folder that a goal wouldn't see.
    @State private var uncommitted = 0
    @State private var isNewProject = false
    @State private var hasBudget = false
    /// Which project, which brain and the budget: most goals need none of them.
    @State private var showsOptions = false
    @State private var budget = GoalBudget()
    @State private var brain: Brain?

    init(model: AppModel, draft: GoalDraft? = nil) {
        let draft = draft ?? GoalDraft()
        self.model = model
        (_title, _prompt) = (State(initialValue: draft.title), State(initialValue: draft.prompt))
        let known = model.staff.projects.first { $0.name == draft.project }
        _project = State(initialValue: known ?? Project(name: draft.project))
    }

    /// The chosen project's folder, when it has one.
    private var folder: ProjectPage? { isNewProject ? nil : model.projects.first { $0.name == project.name } }
    private var picker: some View {
        // The Staff page may not have read a project that was just added.
        let known = model.staff.projects
        let added = model.projects.filter { page in !known.contains { $0.name == page.name } }
        return ProjectPicker(
            projects: known + added.map { Project(name: $0.name) }, project: $project, isNew: $isNewProject)
    }

    var body: some View {
        AskSheet(
            title: "New goal",
            words: "Your folders change only when you click Merge, and nothing is pushed or published.",
            width: 520
        ) {
            Section {
                TextField("Title", text: $title).accessibilityIdentifier("goal-title")
                LabeledContent("What you want") {
                    TextEditor(text: $prompt).font(.body).scrollContentBackground(.hidden).frame(height: 110)
                        .multilineTextAlignment(.leading)
                        .accessibilityLabel("What you want").accessibilityIdentifier("goal-prompt")
                }
            }
            // With folders of the owner's to work in, where a goal goes matters; without, it's an option.
            if !model.projects.isEmpty {
                Section {
                    picker
                    if let folder {
                        LabeledContent {
                            Text(folder.shortPath).font(Theme.mono).lineLimit(1).truncationMode(.middle)
                        } label: {
                            Text("Folder")
                            Text(folder.access.title(folder.kind))
                        }
                    }
                }
                if uncommitted > 0 { UncommittedNote(count: uncommitted) }
            }
            Section {
                DisclosureGroup("Options", isExpanded: $showsOptions) {
                    if model.projects.isEmpty { picker }
                    GoalBrainPicker(brains: model.staff.brains, brain: $brain)
                    Toggle("Set a usage budget", isOn: $hasBudget).accessibilityIdentifier("goal-budget")
                    if hasBudget { BudgetFields(budget: $budget) }
                }
                .accessibilityIdentifier("goal-options")
            }
            if let reason = model.waitReason {
                Label {
                    Text("\(reason) HQ will keep this goal in the queue and start it by itself.")
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("goal-will-wait")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.lamp)
                        .accessibilityLabel("Warning")
                }
            }
        } action: {
            Button(model.waitReason == nil ? "Give it to the CEO" : "Queue this goal") {
                model.startGoal(
                    title: title.trimmed, prompt: prompt.trimmed, project: project,
                    budget: hasBudget ? budget : GoalBudget(), brain: brain)
                dismiss()
            }
            .disabled(missing != nil)
            .help(missing ?? "")
            .accessibilityIdentifier("give-to-ceo")
        }
        .task { await model.readStaff() }
        .task(id: folder?.name) {
            uncommitted = 0
            guard let name = folder?.name, let office = model.office else { return }
            uncommitted = await office.uncommitted(in: name)
        }
    }

    /// Why the goal can't be given yet.
    private var missing: String? {
        if title.trimmed.isEmpty || prompt.trimmed.isEmpty { return "Give the goal a title and a description." }
        return isNewProject && project.name.trimmed.isEmpty ? "Give the new project a name." : nil
    }
}

/// Which brain does a goal's work; hidden while there is only Claude Code.
struct GoalBrainPicker: View {
    let brains: [Brain]
    @Binding var brain: Brain?

    var body: some View {
        if brains.count > 1 {
            Picker(selection: $brain) {
                Text("Default").tag(Brain?.none)
                ForEach(brains, id: \.self) { Text($0.title).tag(Brain?.some($0)) }
            } label: {
                Text("Brain for this goal")
                Text(
                    brains.first == .claudeCode
                        ? "The CEO, the reviewers and work that needs the web stay on Claude Code."
                        : "The CEO and the reviewers stay on \(brains[0].title), and only read.")
            }
            .accessibilityIdentifier("goal-brain")
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Goals with a Report, and the selected one's Report with Merge and Discard.
struct ReportsView: View {
    @Bindable var model: AppModel

    /// Only the chosen goal's, when the sidebar chose one that has a Report.
    var reports: [GoalSummary] {
        let all = model.goals.filter { $0.report != nil }
        let one = all.filter { $0.id == model.goalOnPage?.id }
        return one.isEmpty ? all : one
    }

    var body: some View {
        if reports.isEmpty {
            EmptyPage("No Reports yet. Finished goals land here.", "doc.text", "New goal") { model.showNewGoal = true }
        } else {
            VStack(spacing: 0) {
                OnlyGoalLine(model: model)
                both
            }
            .accessibilityIdentifier("reports")
        }
    }

    private var both: some View {
        HSplitView {
            List(reports, selection: $model.reportShown) { goal in
                VStack(alignment: .leading, spacing: 2) {
                    Text(goal.title).font(Theme.headline)
                    Text(goal.stateLine).font(Theme.label).foregroundStyle(Theme.textMuted)
                }
                .tag(goal.id)
            }
            .frame(minWidth: 220, idealWidth: 260)
            ReportDetail(model: model, goal: reports.first { $0.id == model.reportShown } ?? reports[0])
        }
    }
}

struct ReportDetail: View {
    let model: AppModel
    let goal: GoalSummary
    /// In its own window.
    var isAlone = false
    @Environment(\.openWindow) private var openWindow
    @State private var meetings: [MeetingEntry] = []
    @State var folder: URL?
    @State private var isMerging = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    MarkdownView(text: goal.report ?? "")
                    ForEach(meetings) { meeting in
                        Button("Meeting: \(meeting.question)") { model.openMeeting("\(meeting.id)") }
                            .buttonStyle(TextButton())
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .task(id: goal.id) {
                meetings = ((try? await model.office?.meetings()) ?? []).filter { $0.goal == goal.id }
            }
            .task(id: "\(goal.id) \(goal.state)") {
                guard let office = model.office else { return }
                folder = try? await office.folder(of: goal.id)
            }
            Divider()
            HStack(spacing: 8) {
                Menu("Open in", systemImage: "arrow.up.forward.app") {
                    if !isAlone {
                        Button("Its own window") { openWindow(id: ReportWindow.id, value: goal.id) }
                            .keyboardShortcut("o").accessibilityIdentifier("open-report-window")
                    }
                    if let folder { OpenInButtons(folder: folder) }
                }
                .fixedSize()
                .help(
                    folder != nil && goal.state == .readyToMerge
                        ? "Changes you make in the files now aren't merged." : "The Report, and the files it is about"
                )
                .accessibilityIdentifier("open-in")
                Spacer(minLength: 8)
                if goal.state == .readyToMerge {
                    DiscardButton(goal: goal, model: model, id: "discard")
                    if goal.project == nil {
                        Button("Merge into main") { model.merge(goal.id) }.mainButton().accessibilityIdentifier("merge")
                    } else {
                        Button("Merge…") { isMerging = true }.mainButton().accessibilityIdentifier("merge")
                    }
                }
            }
            .padding(12)
        }
        .sheet(isPresented: $isMerging) { MergeSheet(goal: goal, model: model) }
    }
}

/// The plain Usage page (trial-run finding 7): tokens and tool calls per goal, from each run's result.
struct UsageView: View {
    let model: AppModel

    var body: some View {
        Group {
            if model.usageUnreadable, model.usage.isEmpty {
                ContentUnavailableView(
                    "Couldn't read the usage. HQ tries again every two seconds.",
                    systemImage: "exclamationmark.triangle.fill")
            } else if model.usage.isEmpty {
                EmptyPage("No usage yet. It appears after the first run.", "chart.bar", "New goal") {
                    model.showNewGoal = true
                }
            } else {
                List {
                    Section {
                        ForEach(model.usage) { goal in
                            DisclosureGroup {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(UsageView.line(goal))
                                    if !goal.brains.isEmpty {
                                        Text(goal.brains.map(\.line).joined(separator: " · "))
                                            .accessibilityIdentifier("usage-brains")
                                    }
                                    if let split = goal.split {
                                        Text(split.line).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .font(Theme.label).foregroundStyle(Theme.textMuted).monospacedDigit()
                            } label: {
                                LabeledContent(goal.title) {
                                    Text("\(goal.totalTokens.formatted(.number.notation(.compactName))) tokens")
                                        .monospacedDigit()
                                }
                            }
                            .padding(.vertical, 4)
                            .accessibilityIdentifier("usage-\(goal.id)")
                        }
                    } footer: {
                        if model.usageUnreadable {
                            Label(
                                "Couldn't read the usage just now. These are the last numbers.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(Theme.label).foregroundStyle(Theme.trouble)
                        }
                        Text("Counted from the runs on your own plans. HQ never uses an API key.")
                            .font(Theme.label).foregroundStyle(Theme.textMuted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("usage")
    }

    /// "3 runs · 17 tool calls · 452,310 tokens (440,100 from cache)".
    nonisolated static func line(_ goal: GoalUsage) -> String {
        let runs = "\(goal.runs) \(goal.runs == 1 ? "run" : "runs")"
        let tools = "\(goal.toolCalls.formatted()) tool \(goal.toolCalls == 1 ? "call" : "calls")"
        let cached = goal.cacheReadTokens + goal.cacheWriteTokens
        let tokens =
            "\(goal.totalTokens.formatted()) tokens" + (cached > 0 ? " (\(cached.formatted()) from cache)" : "")
        return [runs, tools, tokens].joined(separator: " · ")
    }
}

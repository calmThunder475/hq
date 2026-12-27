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
            .confirmationDialog("Discard \u{201C}\(goal.title)\u{201D}?", isPresented: $asking) {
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
                if let model = task.modelLine {
                    Text(model).font(Theme.label).foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let detail = task.detail, case .blocked = task.state {
                    Text(detail).font(Theme.mono).foregroundStyle(Theme.textMuted).lineLimit(3)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("task-\(task.id)")
    }
}

struct NewGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: AppModel
    @State private var title = ""
    @State private var prompt = ""
    @State private var project = Project(name: Project.general)
    @State private var isNewProject = false
    @State private var hasBudget = false
    @State private var budget = GoalBudget()
    @State private var brain: Brain?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New goal").font(Theme.title)
            Text(
                "The team works in HQ's own scratch folder. Nothing touches your projects, and nothing leaves this Mac."
            )
            .font(Theme.body).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            TextField("Title", text: $title).textFieldStyle(.roundedBorder).accessibilityIdentifier("goal-title")
            TextEditor(text: $prompt)
                .font(Theme.body).frame(minHeight: 120)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
                .accessibilityIdentifier("goal-prompt")
            ProjectPicker(projects: model.staff.projects, project: $project, isNew: $isNewProject)
            GoalBrainPicker(brains: model.staff.brains, brain: $brain)
            Toggle("Set a usage budget", isOn: $hasBudget).accessibilityIdentifier("goal-budget")
            if hasBudget { BudgetFields(budget: $budget).padding(.leading, 20) }
            if let reason = model.waitReason {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.brick)
                        .accessibilityLabel("Warning")
                    Text("\(reason) HQ will keep this goal in the queue and start it by itself.")
                        .font(Theme.body).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("goal-will-wait")
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button(model.waitReason == nil ? "Give it to the CEO" : "Queue this goal") {
                    model.startGoal(
                        title: title.trimmed, prompt: prompt.trimmed, project: project,
                        budget: hasBudget ? budget : GoalBudget(), brain: brain)
                    dismiss()
                }
                .mainButton()
                .keyboardShortcut(.defaultAction)
                .disabled(missing != nil)
                .help(missing ?? "")
                .accessibilityIdentifier("give-to-ceo")
            }
        }
        .padding(20)
        .frame(width: 500)
        .task { await model.readStaff() }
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
            VStack(alignment: .leading, spacing: 4) {
                Picker("Brain for this goal", selection: $brain) {
                    Text("Default").tag(Brain?.none)
                    ForEach(brains, id: \.self) { Text($0.title).tag(Brain?.some($0)) }
                }
                .fixedSize().accessibilityIdentifier("goal-brain")
                Text(
                    brains.first == .claudeCode
                        ? "The CEO, the reviewers and work that needs the web stay on Claude Code."
                        : "The CEO and the reviewers stay on \(brains[0].title), and only read."
                )
                .font(Theme.label).foregroundStyle(Theme.textMuted)
            }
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
            ContentUnavailableView("No Reports yet. Finished goals land here.", systemImage: "doc.text")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                if let folder { OpenInButtons(folder: folder) }
                if !isAlone {
                    Button("Open in a window") { openWindow(id: ReportWindow.id, value: goal.id) }
                        .keyboardShortcut("o").help("Open this Report in its own window (⌘O)")
                        .accessibilityIdentifier("open-report-window")
                }
                if folder != nil, goal.state == .readyToMerge {
                    Text("Changes you make in the files now aren't merged.").font(Theme.label)
                        .foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if goal.state == .readyToMerge {
                    DiscardButton(goal: goal, model: model, id: "discard")
                    Button("Merge into main") { model.merge(goal.id) }
                        .mainButton()
                        .accessibilityIdentifier("merge")
                }
            }
            .padding(12)
        }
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
                ContentUnavailableView(
                    "No usage yet. It appears here once an employee has run.", systemImage: "chart.bar")
            } else {
                List {
                    Section {
                        ForEach(model.usage) { goal in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(goal.title).font(Theme.headline)
                                Text(UsageView.line(goal)).font(Theme.label).foregroundStyle(Theme.textMuted)
                                    .monospacedDigit()
                                if !goal.brains.isEmpty {
                                    Text(goal.brains.map(\.line).joined(separator: " · ")).font(Theme.label)
                                        .foregroundStyle(Theme.textMuted).monospacedDigit()
                                        .accessibilityIdentifier("usage-brains")
                                }
                                if let split = goal.split {
                                    Text(split.line).font(Theme.label).foregroundStyle(Theme.textMuted)
                                        .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("usage-\(goal.id)")
                        }
                    } footer: {
                        if model.usageUnreadable {
                            Label(
                                "Couldn't read the usage just now. These are the last numbers.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(Theme.label).foregroundStyle(Theme.brick)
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

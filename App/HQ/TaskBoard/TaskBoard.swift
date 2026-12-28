import HQRuntime
import SwiftUI

/// The Task board: goals in progress, then finished ones, each with its tasks. A plain stack and not a `List`, which
/// keeps old row heights when a row grows (trial findings 3 and 27a).
struct GoalList: View {
    let model: AppModel

    var body: some View {
        // A discarded goal is gone from the board; its history is in ~/HQ/history.
        VStack(spacing: 0) {
            OnlyGoalLine(model: model)
            TaskBoard(
                goals: model.goalOnPage.map { [$0] } ?? model.goals.filter { $0.state != .discarded }, model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("goals")
    }
}

struct TaskBoard: View {
    let goals: [GoalSummary]
    let model: AppModel
    /// Goals the owner opened or closed. The others show their tasks while in progress.
    @State private var turned: Set<String> = []

    var body: some View {
        if goals.isEmpty {
            EmptyPage("No goals yet. Give the CEO one.", "list.bullet.rectangle", "New goal") {
                model.showNewGoal = true
            }
        } else {
            ScrollView { content }.background(Theme.surface)
        }
    }

    /// The whole board: what the snapshot test renders.
    var content: some View {
        VStack(alignment: .leading, spacing: 24) {
            group("In progress", goals.filter { !$0.isFinished })
            group("Finished", goals.filter(\.isFinished))
            if goals.count == 1, let next = goals.first?.nextStep {
                Text(next).font(Theme.body).foregroundStyle(Theme.textMuted).fixedSize(
                    horizontal: false, vertical: true
                )
                .accessibilityIdentifier("next-step")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func group(_ title: String, _ goals: [GoalSummary]) -> some View {
        if !goals.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(title) (\(goals.count))").font(Theme.section).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(goals) { goal in
                    GoalRow(goal: goal, model: model, isOpen: isOpen(goal)) {
                        turned.formSymmetricDifference([goal.id])
                    }
                    if isOpen(goal) { TaskRows(goal: goal, model: model) }
                    Divider()
                }
            }
        }
    }

    private func isOpen(_ goal: GoalSummary) -> Bool { turned.contains(goal.id) == goal.isFinished }
}

private struct TaskRows: View {
    let goal: GoalSummary
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if goal.tasks.isEmpty {
                Text("The tasks show here once the CEO has made the plan.")
                    .font(Theme.label).foregroundStyle(Theme.textMuted)
            }
            ForEach(goal.tasks) { task in
                TaskRow(task: task, line: goal.waitsFor == nil ? task.line(among: goal.tasks) : "Planned")
                    .contextMenu { TaskPinMenu(model: model, target: "\(goal.id)/\(task.id)") }
            }
        }
        .padding(.leading, 24).padding(.bottom, 8)
    }
}

/// One goal, always the same shape: a chevron, its title, where it stands and since when, and its buttons.
struct GoalRow: View {
    let goal: GoalSummary
    let model: AppModel
    let isOpen: Bool
    let toggle: () -> Void
    @State private var isBringing = false
    @State private var isDiscarding = false
    @State private var isBudgeting = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textMuted)
            .accessibilityLabel(isOpen ? "Hide tasks" : "Show tasks")
            words
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: toggle)
            buttons.controlSize(.small)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("goal-\(goal.id)")
        .sheet(isPresented: $isBringing) { BringSheet(goal: goal, model: model) }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(goal.title).font(Theme.headline).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if goal.isPlanning { ProgressView().controlSize(.mini).accessibilityHidden(true) }
                Text("\(goal.stateLine) · \(goal.startedLine(now: .now))").monospacedDigit()
            }
            .font(Theme.label).foregroundStyle(Theme.textMuted)
            if goal.budget.isSet {
                Text("Budget: \(goal.used.line(of: goal.budget))").font(Theme.label).foregroundStyle(Theme.textMuted)
                    .monospacedDigit().accessibilityIdentifier("budget-line-\(goal.id)")
            }
            if let activity = goal.activity {
                Text(activity).font(Theme.label).foregroundStyle(Theme.textMuted).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = goal.problem {
                Text(problem).font(Theme.mono).foregroundStyle(Theme.trouble)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if goal.queued, model.selfTestNeeded {
                SelfTestControl(model: model, id: "goal-self-test").controlSize(.small)
            }
        }
    }

    /// The next thing to do is a button; the rest is in the menu beside it.
    private var buttons: some View {
        HStack(spacing: 8) {
            if goal.report != nil {
                Button("Open report") { model.openReport(goal.id) }.accessibilityIdentifier("open-report-\(goal.id)")
            }
            Menu {
                if goal.isFinished, goal.project != nil {
                    // Merged into the owner's own project already.
                    Button("Show the Report") { model.openReport(goal.id) }
                } else if goal.isFinished {
                    Button("Review and bring into your project…") { isBringing = true }
                        .accessibilityIdentifier("bring-\(goal.id)")
                } else {
                    if [.planning, .awaitingApproval, .running, .budgetPaused].contains(goal.state) {
                        Button("Budget…") { isBudgeting = true }.accessibilityIdentifier("budget-\(goal.id)")
                    }
                    Button("Discard…", role: .destructive) { isDiscarding = true }
                        .accessibilityIdentifier("discard-goal")
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("More for this goal")
            .accessibilityIdentifier("goal-more-\(goal.id)")
            .popover(isPresented: $isBudgeting) {
                BudgetEditor(budget: goal.budget) {
                    model.setBudget(goal.id, $0)
                } close: {
                    isBudgeting = false
                }
            }
            .discardQuestion(goal, model, isPresented: $isDiscarding)
        }
    }
}

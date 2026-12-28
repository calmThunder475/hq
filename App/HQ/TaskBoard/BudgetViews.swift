import HQModel
import HQRuntime
import SwiftUI

/// The two limits of a goal's budget; an empty field is no limit.
struct BudgetFields: View {
    @Binding var budget: GoalBudget

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 6) {
                field("Tool calls", limit(\.toolCalls), "budget-calls")
                field("Tokens", limit(\.tokens), "budget-tokens")
            }
            Text("When it's used up, work stops and HQ asks you.")
                .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func field(_ name: String, _ value: Binding<Int?>, _ id: String) -> some View {
        GridRow {
            Text(name).font(Theme.body)
            TextField(name, value: value, format: .number, prompt: Text("No limit"))
                .textFieldStyle(.roundedBorder).labelsHidden().monospacedDigit().frame(width: 140)
                .accessibilityLabel("Most \(name.lowercased())").accessibilityIdentifier(id)
        }
    }

    /// Nothing below 1 is a limit.
    private func limit(_ part: WritableKeyPath<GoalBudget, Int?>) -> Binding<Int?> {
        Binding {
            budget[keyPath: part]
        } set: {
            budget[keyPath: part] = $0.flatMap { $0 > 0 ? $0 : nil }
        }
    }
}

/// A goal's budget, changed from the Task board.
struct BudgetEditor: View {
    @State var budget: GoalBudget
    let save: (GoalBudget) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Usage budget").font(Theme.headline)
            BudgetFields(budget: $budget)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(budget)
                    close()
                }
                .mainButton().keyboardShortcut(.defaultAction).accessibilityIdentifier("budget-save")
            }
        }
        .padding(16).frame(width: 300)
    }
}

struct BudgetActions {
    var raise: (String, GoalBudget) -> Void = { _, _ in }
    var stop: (String) -> Void = { _ in }
}

/// A goal that used up its budget waits for the owner: more, or stop.
struct BudgetCard: View {
    let goal: GoalSummary
    let actions: BudgetActions
    @State private var budget: GoalBudget

    init(goal: GoalSummary, actions: BudgetActions) {
        self.goal = goal
        self.actions = actions
        _budget = State(initialValue: goal.budget.raised(past: goal.used))
    }

    var body: some View {
        let isEnough = !budget.isExceeded(by: goal.used)
        NeedsYouCard(
            title: "\u{201C}\(goal.title)\u{201D} has used up its budget",
            about: "Used \(goal.used.line(of: goal.budget)). Its work is kept as it is."
        ) {
            BudgetFields(budget: $budget)
            HStack {
                Button("Raise budget") { actions.raise(goal.id, budget) }
                    .mainButton().disabled(!isEnough)
                    .help(isEnough ? "The team goes on where it stopped." : "This is less than the goal has used.")
                    .accessibilityIdentifier("raise-budget")
                Button("Stop goal") { actions.stop(goal.id) }
                    .help("Nothing more is done. Its files stay until you discard the goal.")
                    .accessibilityIdentifier("stop-goal")
            }
        }
    }
}

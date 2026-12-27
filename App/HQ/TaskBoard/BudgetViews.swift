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
            Text("When it's used up, work on this goal stops and HQ asks you. Tokens count as on the Usage page.")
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

/// A goal's budget on the Task board: what is used of it, and a click to change it.
struct BudgetButton: View {
    let goal: GoalSummary
    let save: (GoalBudget) -> Void
    @State private var isOpen = false
    @State private var budget = GoalBudget()

    var body: some View {
        Button("Budget…") {
            budget = goal.budget
            isOpen = true
        }
        .accessibilityIdentifier("budget-\(goal.id)")
        .popover(isPresented: $isOpen) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Usage budget").font(Theme.headline)
                BudgetFields(budget: $budget)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { isOpen = false }
                    Button("Save") {
                        save(budget)
                        isOpen = false
                    }
                    .keyboardShortcut(.defaultAction).accessibilityIdentifier("budget-save")
                }
            }
            .padding(16).frame(width: 300)
        }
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
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.lamp)
                .accessibilityLabel("Needs you")
            VStack(alignment: .leading, spacing: 8) {
                Text("\u{201C}\(goal.title)\u{201D} has used up its budget").font(Theme.headline)
                Text("Used \(goal.used.line(of: goal.budget)). Its work is kept as it is.").font(Theme.body)
                    .monospacedDigit().fixedSize(horizontal: false, vertical: true)
                BudgetFields(budget: $budget)
                HStack {
                    Button("Raise budget") { actions.raise(goal.id, budget) }
                        .disabled(!isEnough)
                        .help(isEnough ? "The team goes on where it stopped." : "This is less than the goal has used.")
                        .accessibilityIdentifier("raise-budget")
                    Button("Stop goal") { actions.stop(goal.id) }
                        .help("Nothing more is done. Its files stay until you discard the goal.")
                        .accessibilityIdentifier("stop-goal")
                }
                .controlSize(.small)
            }
        }
        .padding(.vertical, 8)
    }
}

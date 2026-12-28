import HQRuntime
import SwiftUI

/// A question or a meeting's decision card: one button per option, or an answer of the owner's own.
struct QuestionRow: View {
    let question: PendingQuestion
    let answer: (String) -> Void
    @State private var other = ""
    @Environment(AppModel.self) private var model: AppModel?

    /// Who asks, when it's one person.
    private var asker: String? { model?.snapshot.items.first { $0.id == question.id }?.role }

    var body: some View {
        NeedsYouCard(title: question.heading, about: question.about, asker: asker) {
            Text(question.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if !question.options.isEmpty {
                VStack(spacing: 8) {
                    ForEach(question.options, id: \.self) { option in
                        Divider()
                        row(option)
                    }
                    Divider()
                }
            }
            HStack {
                TextField(question.options.isEmpty ? "Your answer" : "Something else…", text: $other)
                    .textFieldStyle(.roundedBorder)
                Button("Send answer") { answer(other.trimmed) }.disabled(other.trimmed.isEmpty)
                if let again = question.anotherRound(other.trimmed) {
                    Button("Ask another round") { answer(again) }
                        .disabled(other.trimmed.isEmpty)
                        .help("The team answers your question first, and you get a new card.")
                }
            }
        }
        .accessibilityIdentifier("question-\(question.id)")
    }

    private func row(_ option: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(label(option)).fontWeight(.medium)
                    if question.recommended == label(option) {
                        Text("Recommended").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if !detail(option).isEmpty {
                    Text(detail(option)).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            choice(option)
        }
    }

    /// The recommendation is the card's one prominent button when it comes first.
    @ViewBuilder private func choice(_ option: String) -> some View {
        let button = Button("Choose") { answer(option) }.accessibilityLabel(Self.verb(label(option)))
        if question.recommended == label(option), option == question.options.first {
            button.mainButton()
        } else {
            button
        }
    }

    /// "Choose A", but "Try again" and "Yes" as they are.
    static func verb(_ label: String) -> String {
        label.contains(" ") || ["Yes", "No"].contains(label) ? label : "Choose \(label)"
    }

    /// What follows the label; nothing for an option that is only a label.
    func detail(_ option: String) -> String {
        option.components(separatedBy: ": ").dropFirst().joined(separator: ": ")
    }

    /// "A" from "A: SQLite".
    func label(_ option: String) -> String {
        option.components(separatedBy: ": ").first ?? option
    }
}

struct PlanApprovalRow: View {
    let goal: GoalSummary
    let approve: () -> Void

    var body: some View {
        NeedsYouCard(
            title: "The CEO's plan for \u{201C}\(goal.title)\u{201D} is ready",
            about: goal.approvalReason ?? "It waits for you before anyone starts.", asker: "ceo"
        ) {
            if let understood = goal.understood {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What the CEO understood").font(.subheadline).foregroundStyle(.secondary)
                    Text(understood).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if !goal.webTasks.isEmpty {
                Text("Approving it also lets these tasks use the web: \(goal.webTasks.formatted()).")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Approve plan") { approve() }.mainButton()
        }
    }
}

/// A finished goal waits for the owner's Merge or Discard, which are in its Report.
struct ReportRow: View {
    let report: OwnerItem
    let open: () -> Void

    var body: some View {
        NeedsYouCard(
            title: "\u{201C}\(report.title)\u{201D} is ready to merge",
            about: "Read the Report, then merge or discard the work."
        ) {
            Button("Open the Report") { open() }.mainButton().accessibilityIdentifier("open-report")
        }
    }
}

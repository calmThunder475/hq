import HQRuntime
import SwiftUI

/// "Decided by the CEO": plain rows, newest first. Nothing here needs the owner, so there is no colour and no count.
struct DecidedList: View {
    let decisions: [CEODecision]
    var overturn: (CEODecision) -> Void = { _ in }
    var askNextTime: (CEODecision) -> Void = { _ in }

    var body: some View {
        if decisions.isEmpty {
            ContentUnavailableView("The CEO hasn't decided anything yet.", systemImage: "checklist")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(decisions) { decision in
                        DecisionRow(decision: decision, overturn: overturn, askNextTime: askNextTime)
                        Divider()
                    }
                }
                .padding(.horizontal, 16)
            }
            .background(Theme.surface)
            .accessibilityIdentifier("decided-by-ceo")
        }
    }
}

struct DecisionRow: View {
    let decision: CEODecision
    var overturn: (CEODecision) -> Void = { _ in }
    var askNextTime: (CEODecision) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(decision.choice).font(Theme.headline).lineLimit(4).textSelection(.enabled)
                Spacer(minLength: 12)
                When(date: decision.date)
            }
            Text(decision.question).font(Theme.body).lineLimit(4).textSelection(.enabled)
            if !decision.why.isEmpty { muted("Why: \(decision.why)") }
            muted("Allowed by: \(decision.rule)")
            HStack {
                muted(decision.about)
                Spacer()
                if decision.wasOverturned { muted("You overturned this") }
                if decision.canOverturn {
                    Button("Overturn") { overturn(decision) }
                        .help("Puts everything back as it was, and asks you instead.")
                        .accessibilityIdentifier("overturn")
                }
                if decision.asksNextTime {
                    muted("You'll be asked next time")
                } else {
                    Button("Next time ask me") { askNextTime(decision) }
                        .help("Adds a rule to Settings, Approvals.")
                        .accessibilityIdentifier("ask-next-time")
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(Theme.label).foregroundStyle(Theme.textMuted).lineLimit(3)
    }
}

/// "4 min ago" under a day, the date and time after that (DESIGN.md, copy rules).
struct When: View {
    let date: Date

    var body: some View {
        Text(Self.words(date, now: Date())).font(Theme.label).foregroundStyle(Theme.textMuted).monospacedDigit()
            .help(date.formatted(date: .abbreviated, time: .shortened))
    }

    static func words(_ date: Date, now: Date) -> String {
        let past = now.timeIntervalSince(date)
        if past < 60 { return "Just now" }
        if past < 3600 { return "\(Int(past / 60)) min ago" }
        if past < 24 * 3600 { return "\(Int(past / 3600)) h ago" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

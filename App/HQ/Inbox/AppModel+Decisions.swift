import HQModel
import HQRuntime

/// What the CEO decided, and who decides what.
extension AppModel {
    func pullDecisions(_ office: Office) async {
        if let read = try? await office.decisions(), read != decisions { decisions = read }
        if office.decisionRights != rights { rights = office.decisionRights }
    }

    var decisionRights: DecisionRights {
        get { rights }
        set {
            rights = newValue
            act("That setting wasn't saved") { try $0.setDecisionRights(newValue) }
        }
    }

    func overturn(_ decision: CEODecision) {
        act("It couldn't be overturned", done: "Overturned. The question is in your Inbox.") {
            try await $0.overturn(decision.id)
        }
    }

    func askNextTime(_ decision: CEODecision) {
        act("The rule wasn't added", done: "HQ will ask you next time. The rule is in Settings, Approvals.") {
            try await $0.askNextTime(decision.id)
        }
    }
}

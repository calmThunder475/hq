import Foundation
import HQCompany
import HQModel
import HQOrchestrator
import HQRuntime

/// The owner's actions on goals (M4's trial list): start one, answer a question, approve a plan, Merge, Discard.
extension AppModel {
    /// The Inbox's count, the menu bar's and the outbox's parcels are one list.
    var waitingCount: Int { snapshot.items.count }

    func startGoal(
        title: String, prompt: String, project: Project, budget: GoalBudget = GoalBudget(),
        brain: Brain? = nil
    ) {
        guard let office else { return }
        Task {
            do {
                let kept = try await office.setProject(project.name, priority: project.priority)
                try await office.startGoal(
                    title: title, prompt: prompt, project: kept.name, budget: budget, brain: brain)
                section = .taskBoard  // its row says how it goes, so no message is needed
            } catch {
                notice = "That goal couldn't start: \(error)"
            }
            await pull(office)
        }
    }

    func answer(question id: String, _ answer: String) {
        act("That answer didn't go through") { try await $0.answer(question: id, answer) }
    }

    func approvePlan(_ goal: String) {
        act("The plan couldn't be approved") { try await $0.approvePlan(goal) }
    }

    var budgetActions: BudgetActions {
        BudgetActions(
            raise: { [weak self] in self?.setBudget($0, $1) },
            stop: { [weak self] id in self?.act("The goal couldn't be stopped") { try await $0.stopGoal(id) } })
    }

    func setBudget(_ goal: String, _ budget: GoalBudget) {
        act("The budget couldn't be changed") { try await $0.setBudget(goal, budget) }
    }

    func merge(_ goal: String) {
        act("Merge didn't happen", done: "Merged into HQ's copy. Your own projects are unchanged.") {
            try await $0.merge(goal)
        }
    }

    func discard(_ goal: String) {
        act(
            "Discard didn't happen",
            done: "Discarded. Any worktrees are in the Trash and its history is in ~/HQ/history."
        ) {
            try await $0.discard(goal)
        }
    }

    func act(_ failure: String, done: String? = nil, _ body: @escaping (Office) async throws -> Void) {
        guard let office else { return }
        Task {
            do {
                try await body(office)
                if let done { announce(done) }
            } catch {
                notice = "\(failure): \(error)"
            }
            await pull(office)
        }
    }

    func recheck() async {
        guard let office else { return }
        await office.refresh()
        await pull(office)
    }

    func runDemo() {
        showReadiness = false
        defaults.set(true, forKey: Self.readinessSeenKey)
        guard let office else { return }
        Task {
            do { try await office.runDemo() } catch { notice = "The demo couldn't start: \(error)" }
            await pull(office)
        }
    }

    // MARK: Models

    /// One change in Settings → Models or a task's pin; a refusal says why, in Settings and in the window.
    func route(_ change: (ModelRouter) throws -> Void) {
        guard let office else { return }
        do {
            try change(office.router)
            modelsProblem = nil
        } catch {
            modelsProblem = String(describing: error)
            notice = modelsProblem
        }
        Task { await pull(office) }
    }

    func readModels() {
        guard let office else { return }
        Task {
            let read = await office.readModels()
            modelsProblem = read ? nil : "HQ couldn't read the list from Claude Code, so it keeps the last one."
            await pull(office)
        }
    }

    func dismissOwnerNotice(_ id: String) {
        guard let office else { return }
        Task {
            if id.hasPrefix("brain-") {
                await office.dismissBrainNotice()
            } else if await !office.dismissNotice(id) {
                try? office.router.dismissNotice()
            }
            await pull(office)
        }
    }
}

extension ApprovalAnswer {
    /// What the owner's click did, for the line under the toolbar.
    var done: String {
        switch self {
        case .allowOnce: "Allowed for this run."
        case .alwaysForEmployee: "Always allowed for them from now on. You can take it back in the Staff window."
        case .allowNetwork(let domains): "\(domains.formatted()) allowed for this run."
        case .deny: "Denied. They have been told."
        }
    }
}

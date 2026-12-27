import HQModel
import HQOrchestrator
import HQRuntime
import SwiftUI

/// Settings → Models (owner change 7): the model and effort behind each size, the floors, and the owner's pins.
struct ModelsSettings: View {
    let model: AppModel

    var page: ModelsPage { model.models }

    var body: some View {
        Form {
            if let problem = model.modelsProblem {
                Text(problem).font(Theme.body).foregroundStyle(Theme.brick).textSelection(.enabled)
                    .accessibilityIdentifier("models-problem")
            }
            BrainsSection(model: model)
            sizes
            floors
            PinsSection(model: model)
            list
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 620)
        .sheet(item: Binding(get: { model.brainSheet }, set: { model.brainSheet = $0 })) {
            BrainSheetView(sheet: $0, model: model)
        }
        .accessibilityIdentifier("models-settings")
    }

    private var sizes: some View {
        Section {
            ForEach(ModelTier.allCases, id: \.self) { tier in
                Picker(tier.name, selection: tierModel(tier)) {
                    Text("Automatic (\(page.catalog.name(automatic(tier))))").tag(String?.none)
                    ForEach(page.catalog.choices) { Text($0.name).tag(String?.some($0.value)) }
                }
                .accessibilityIdentifier("tier-\(tier.rawValue)")
                if !page.efforts(for: tier).isEmpty {
                    Picker("\(tier.name) effort", selection: effort(tier)) {
                        ForEach(page.efforts(for: tier), id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                }
            }
        } header: {
            Text("Sizes of Claude Code's models")
        } footer: {
            note("HQ picks a size for every run: Small for chores, Medium for everyday work, Large for the hard parts.")
        }
    }

    private var floors: some View {
        Section {
            ForEach(ModelsSettings.floorKinds, id: \.self) { kind in
                Picker(ModelsSettings.name(kind), selection: floor(kind)) {
                    Text("No floor").tag(ModelTier?.none)
                    ForEach(ModelTier.allCases, id: \.self) { Text("At least \($0.name)").tag(ModelTier?.some($0)) }
                }
            }
        } header: {
            Text("Floors")
        } footer: {
            note("HQ never goes below a floor, even near your usage limit or against a pin.")
        }
    }

    private var list: some View {
        Section {
            ForEach(page.catalog.choices) { entry in
                LabeledContent {
                    Text(page.catalog.tier(of: entry.value)?.name ?? "Not sorted").font(Theme.label)
                        .foregroundStyle(Theme.textMuted)
                } label: {
                    Text(entry.name).font(Theme.body)
                    if let words = entry.description {
                        Text(words).font(Theme.label).foregroundStyle(Theme.textMuted)
                    }
                }
            }
            Button("Read the list again") { model.readModels() }
        } header: {
            Text("What Claude Code offers\(page.catalog.cliVersion.map { " (\($0))" } ?? "")")
        } footer: {
            note("Read from Claude Code when HQ starts. Reading it uses no quota.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.label).foregroundStyle(Theme.textMuted)
    }

    private func automatic(_ tier: ModelTier) -> String { page.catalog.pick(tier)?.value ?? "" }

    private func tierModel(_ tier: ModelTier) -> Binding<String?> {
        Binding(
            get: { page.settings.models[tier] }, set: { value in model.route { try $0.setModel(value, for: tier) } })
    }

    private func effort(_ tier: ModelTier) -> Binding<Effort> {
        let wanted = page.settings.efforts[tier] ?? .medium
        return Binding(
            get: { page.catalog.effort(wanted, for: page.model(for: tier)) ?? wanted },
            set: { value in model.route { try $0.setEffort(value, for: tier) } })
    }

    private func floor(_ kind: WorkKind) -> Binding<ModelTier?> {
        Binding(
            get: { page.settings.floors[kind] }, set: { value in model.route { try $0.setFloor(value, for: kind) } })
    }

    /// The three floored from the start first, then the other work an owner may want to hold up.
    static let floorKinds: [WorkKind] = [.securityReview, .finalReview, .decisionCard, .riskyReview, .code, .writing]

    static func name(_ kind: WorkKind) -> String {
        switch kind {
        case .securityReview: "Security reviews"
        case .finalReview: "Final reviews before your projects"
        case .decisionCard: "Decision cards"
        case .riskyReview: "Large or risky reviews"
        case .code: "Everyday code"
        case .writing: "Writing"
        default: kind.words.prefix(1).uppercased() + kind.words.dropFirst()
        }
    }
}

/// The owner's pins, and adding one for an employee or a project. A task is pinned from its row on the Task board.
struct PinsSection: View {
    let model: AppModel
    @State private var target = ""
    @State private var pinned = ""

    var page: ModelsPage { model.models }

    var body: some View {
        Section {
            ForEach(page.settings.pins) { pin in
                LabeledContent {
                    Text(page.catalog.name(pin.model)).font(Theme.body)
                    Button("Remove") { model.route { try $0.unpin(pin.id) } }.controlSize(.small)
                } label: {
                    Text(PinsSection.name(pin)).font(Theme.body)
                }
            }
            Picker("Always use", selection: $pinned) {
                Text("Choose a model").tag("")
                ForEach(page.catalog.choices) { Text($0.name).tag($0.value) }
            }
            Picker("For", selection: $target) {
                Text("Choose an employee or a project").tag("")
                ForEach(targets) { Text(PinsSection.name($0)).tag($0.id) }
            }
            Button("Add pin") {
                guard var pin = targets.first(where: { $0.id == target }) else { return }
                pin.model = pinned
                model.route { try $0.pin(pin) }
            }
            .disabled(target.isEmpty || pinned.isEmpty)
            .help(target.isEmpty || pinned.isEmpty ? "Choose a model and who it's for." : "")
            .accessibilityIdentifier("add-pin")
        } header: {
            Text("Pins")
        } footer: {
            Text("A pin wins over HQ's choice, but not over a floor. Pin one task from its row on the Task board.")
                .font(Theme.label).foregroundStyle(Theme.textMuted)
        }
    }

    private var targets: [ModelPin] {
        page.employees.map { ModelPin(scope: .employee, target: $0, model: "") }
            + page.projects.map { ModelPin(scope: .project, target: $0, model: "") }
    }

    /// "Backend developer", "Project default", "Task t2 of add-a-parser-1a2b3c".
    static func name(_ pin: ModelPin) -> String {
        switch pin.scope {
        case .employee:
            return PendingApproval(
                id: "", goal: "", task: "", role: pin.target, tool: "", summary: "", pattern: nil, domains: [],
                createdAt: .distantPast
            ).requester
        case .project: return "Project \(pin.target)"
        case .task:
            let parts = pin.target.split(separator: "/")
            return parts.count == 2 ? "Task \(parts[1]) of \(parts[0])" : "Task \(pin.target)"
        }
    }
}

/// A task's own pin, from its row's context menu.
struct TaskPinMenu: View {
    let model: AppModel
    let target: String

    var pin: ModelPin? { model.models.settings.pins.first { $0.scope == .task && $0.target == target } }

    var body: some View {
        Menu("Always run this task on") {
            ForEach(model.models.catalog.choices) { entry in
                Button(entry.name) {
                    model.route { try $0.pin(ModelPin(scope: .task, target: target, model: entry.value)) }
                }
            }
        }
        if let pin { Button("Remove this task's pin") { model.route { try $0.unpin(pin.id) } } }
    }
}

/// Something HQ tells the owner that needs no answer, such as nearing a usage limit.
struct NoticeRow: View {
    let notice: OwnerNotice
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(Theme.info).accessibilityLabel("Notice")
            Text(notice.text).font(Theme.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Got it") { dismiss() }.controlSize(.small).accessibilityIdentifier("dismiss-notice")
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }
}

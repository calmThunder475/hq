import HQModel
import HQRuntime
import SwiftUI

/// First launch (owner change 20): which brain mainly, then who takes over and how each gets Ready.
struct BrainsStep: View {
    let model: AppModel
    let step: BrainStep
    @State private var main: Brain

    init(model: AppModel, step: BrainStep) {
        self.model = model
        self.step = step
        _main = State(initialValue: model.brains.first?.brain ?? .claudeCode)
    }

    var body: some View {
        Group {
            switch step {
            case .main: question
            case .order: order
            }
        }
        .sheet(item: Binding(get: { model.brainSheet }, set: { model.brainSheet = $0 })) {
            BrainSheetView(sheet: $0, model: model)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brains-step")
    }

    private var question: some View {
        SetupPage(
            symbol: "brain", title: "Your brains",
            words: "Which do you use mainly? HQ works with your own subscription. "
                + "You can change this later in Settings, Models."
        ) {
            Section {
                Picker("Main brain", selection: $main) {
                    ForEach(Brain.mains, id: \.self) { brain in
                        let place = Text(found(brain) ? "Found on this Mac" : "Not on this Mac yet")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("\(brain.title)\n\(place)").tag(brain)
                    }
                }
                .pickerStyle(.inline).labelsHidden()
                .accessibilityIdentifier("main-brain")
            } footer: {
                Text(BrainWords.leads(main)).foregroundStyle(.secondary)
            }
            if let warning = BrainWords.provider(main) {
                Label {
                    Text(warning)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        .accessibilityHidden(true)
                }
            }
        } leading: {
            // Asked again when HQ opens next.
            Button("Set up later") { model.showReadiness = false }.keyboardShortcut(.cancelAction)
        } buttons: {
            Button("Continue") { model.useMainly(main) }
                .mainButton().keyboardShortcut(.defaultAction).accessibilityIdentifier("brains-continue")
        }
    }

    private var order: some View {
        SetupPage(
            symbol: "arrow.triangle.branch", title: "Who takes over?",
            words: "\(BrainWords.fallback) Drag to change the order, and leave off what you don't use."
        ) {
            BrainRows(model: model)
        } leading: {
            Button("Back") { model.brainStep = .main }.keyboardShortcut(.cancelAction)
        } buttons: {
            Button("Done") { model.finishBrainStep() }
                .mainButton().keyboardShortcut(.defaultAction).accessibilityIdentifier("brains-done")
        }
    }

    private func found(_ brain: Brain) -> Bool { model.brains.contains { $0.brain == brain && $0.path != nil } }
}

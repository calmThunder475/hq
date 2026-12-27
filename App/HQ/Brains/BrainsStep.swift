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
        VStack(alignment: .leading, spacing: 16) {
            switch step {
            case .main: question
            case .order: order
            }
        }
        .padding(20)
        .frame(width: 560)
        .sheet(item: Binding(get: { model.brainSheet }, set: { model.brainSheet = $0 })) {
            BrainSheetView(sheet: $0, model: model)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brains-step")
    }

    @ViewBuilder private var question: some View {
        Text("Your brains").font(Theme.title)
        Text(
            "Which do you use mainly? HQ works with your own subscription. "
                + "You can change this later in Settings, Models."
        )
        .font(Theme.body).fixedSize(horizontal: false, vertical: true)
        Picker("Main brain", selection: $main) {
            ForEach(Brain.mains, id: \.self) { brain in
                Text("\(brain.title) (\(found(brain) ? "found on this Mac" : "not on this Mac yet"))").tag(brain)
            }
        }
        .pickerStyle(.radioGroup).labelsHidden()
        .accessibilityIdentifier("main-brain")
        if let warning = BrainWords.provider(main) { note("exclamationmark.triangle.fill", Theme.brick, warning) }
        note("checkmark.shield", Theme.textMuted, BrainWords.leads(main))
        HStack {
            Spacer()
            Button("Continue") { model.useMainly(main) }
                .mainButton().keyboardShortcut(.defaultAction).accessibilityIdentifier("brains-continue")
        }
    }

    @ViewBuilder private var order: some View {
        Text("Who takes over?").font(Theme.title)
        Text("\(BrainWords.fallback) Drag to change the order, and leave off what you don't use.")
            .font(Theme.body).fixedSize(horizontal: false, vertical: true)
        Form { BrainRows(model: model) }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            .frame(height: 320)
            .background(Theme.surfaceRaised, in: .rect(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.separator))
        HStack {
            Button("Back") { model.brainStep = .main }
            Spacer()
            Button("Done") { model.finishBrainStep() }
                .mainButton().keyboardShortcut(.defaultAction).accessibilityIdentifier("brains-done")
        }
    }

    private func found(_ brain: Brain) -> Bool { model.brains.contains { $0.brain == brain && $0.path != nil } }

    private func note(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        Label {
            Text(text).font(Theme.body).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
        }
    }
}

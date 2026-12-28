import HQCanary
import HQModel
import HQRuntime
import SwiftUI

/// Settings → Models → Brains (owner changes 19 and 20): the main brain, then who takes over, each with where it stands
/// and one button.
struct BrainsSection: View {
    let model: AppModel

    var body: some View {
        Section {
            BrainRows(model: model)
        } header: {
            Text("Brains")
        } footer: {
            Text(BrainWords.leads(model.brains.first?.brain ?? .claudeCode))
                .font(Theme.label).foregroundStyle(Theme.textMuted)
                .help(BrainWords.fallback).accessibilityHint(BrainWords.fallback)
        }
        .accessibilityIdentifier("brains")
    }
}

/// The brains in use in their order, which dragging changes, then the ones that are off.
struct BrainRows: View {
    let model: AppModel

    /// The ones in use, the main one first.
    private var order: [Brain] {
        model.brains.filter { $0.state != .off || model.brainOrder.contains($0.brain) }.map(\.brain)
    }

    var body: some View {
        ForEach(model.brains) { line in
            if let place = order.firstIndex(of: line.brain) {
                row(line, place: place).draggable(line.brain.rawValue)
                    .dropDestination(for: String.self) { dropped, _ in drop(dropped, on: line.brain) }
            } else {
                row(line, place: nil)
            }
            if line.models.count > 1 {
                Picker("Model", selection: Binding(get: { line.version ?? "" }, set: model.useLocalModel)) {
                    ForEach(line.models, id: \.self) { Text($0).tag($0) }
                }
                .accessibilityIdentifier("local-model")
            }
        }
    }

    /// False for the only one that can be the main brain.
    private func canGo(_ brain: Brain) -> Bool { order.filter(Brain.mains.contains) != [brain] }

    private func row(_ line: BrainLine, place: Int?) -> some View {
        BrainRow(line: line, place: place, canGo: canGo(line.brain)) {
            model.press(line)
        } menu: {
            if let place {
                if place > 0 { Button("Move up") { model.move(line.brain, to: order[place - 1]) } }
                if place + 1 < order.count { Button("Move down") { model.move(line.brain, to: order[place + 1]) } }
                if line.brain != .claudeCode { Button("Check again") { model.checkBrain(line.brain) } }
                if canGo(line.brain) { Button("Turn off") { model.turnOff(line.brain) } }
            }
        }
    }

    private func drop(_ dropped: [String], on brain: Brain) -> Bool {
        guard let moved = dropped.first.flatMap(Brain.init(rawValue:)), order.contains(moved) else { return false }
        model.move(moved, to: brain)
        return true
    }
}

struct BrainRow<Items: View>: View {
    let line: BrainLine
    /// Its place in the order; nil when it is off.
    var place: Int?
    var canGo = true
    let press: () -> Void
    @ViewBuilder let menu: () -> Items

    var body: some View {
        LabeledContent {
            if line.isBusy { ProgressView().controlSize(.small).accessibilityHidden(true) }
            if canGo || line.state != .ready {
                Button(BrainWords.button(line), action: press).controlSize(.small)
                    .accessibilityIdentifier("brain-\(line.brain.rawValue)-button")
            }
            if place != nil {
                Menu("More for \(line.brain.title)", systemImage: "ellipsis", content: menu)
                    .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        } label: {
            name
            Label {
                Text(words).font(Theme.label).foregroundStyle(isFailed ? Theme.trouble : Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            } icon: {
                Image(systemName: symbol).foregroundStyle(isFailed ? Theme.brick : tint).accessibilityHidden(true)
            }
            if line.state == .ready, !line.tested.isEmpty {
                Text(line.tested.map(\.detail).joined(separator: " ")).font(Theme.label)
                    .foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            if isFailed || line.state == .installing, !line.said.isEmpty { InstallerSaid(text: line.said) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("brain-\(line.brain.rawValue)")
    }

    private var name: some View {
        HStack(spacing: 6) {
            if place != nil {
                Image(systemName: "line.3.horizontal").foregroundStyle(Theme.textMuted)
                    .help("Drag to change the order").accessibilityHidden(true)
            }
            Text(line.brain.title).font(Theme.body)
            if let place { Text(place == 0 ? "Main" : "Then").font(Theme.label).foregroundStyle(Theme.textMuted) }
        }
    }

    private var isFailed: Bool { if case .failed = line.state { true } else { false } }
    private var tint: Color { line.state == .ready ? Theme.good : Theme.textMuted }

    private var words: String {
        if line.state == .off, place != nil { return "Chosen, not turned on yet" }
        guard line.state == .ready else { return line.words }
        return [line.words, line.version].compactMap(\.self).joined(separator: " · ")
    }

    private var symbol: String {
        switch line.state {
        case .ready: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .off: "circle"
        default: "circle.dotted"
        }
    }
}

/// The end of what the installer printed.
struct InstallerSaid: View {
    let text: String

    var body: some View {
        GroupBox {
            ScrollView {
                Text(text).font(Theme.mono).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(.bottom)
            .frame(height: 88)
        }
        .accessibilityLabel("What the installer said")
    }
}

struct BrainSheetView: View {
    let sheet: BrainSheet
    let model: AppModel

    var body: some View {
        switch sheet {
        case .turnOn(let brain): TurnOnBrain(brain: brain, model: model)
        case .install(let brain): InstallBrain(brain: brain, model: model)
        }
    }
}

/// The owner's yes for one tool, asked once.
struct TurnOnBrain: View {
    let brain: Brain
    let model: AppModel

    var body: some View {
        AskSheet(title: "Turn on \(brain.title)?", cancel: "Not now") {
            if let warning = BrainWords.provider(brain) {
                point("exclamationmark.triangle.fill", warning, tint: Theme.lamp, meaning: "Warning")
            }
            point("person.crop.circle", BrainWords.account(brain))
            point("chart.bar", BrainWords.plan(brain))
            point("checklist", BrainWords.can(brain))
            point(
                "checkmark.shield",
                brain == .local
                    ? "HQ checks that only this Mac can reach it, then runs a short self-test."
                    : "A short self-test runs first and uses a little of that plan.")
        } action: {
            Button("Turn on \(brain.title)") { model.turnOn(brain) }.accessibilityIdentifier("turn-on-brain")
        }
    }

    private func point(_ symbol: String, _ text: String, tint: Color = .accentColor, meaning: String = "") -> some View
    {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityLabel(meaning)
                .accessibilityHidden(meaning.isEmpty)
        }
    }
}

/// Exactly what will run and where it comes from; nothing runs before Install.
struct InstallBrain: View {
    let brain: Brain
    let model: AppModel
    @State private var source = BrainInstall.Source.npm
    @Environment(\.dismiss) private var dismiss

    private var install: BrainInstall { BrainInstall(brain, from: source) }

    var body: some View {
        AskSheet(title: "Install \(brain.title)") {
            Section {
                Picker("With", selection: $source) {
                    Text("npm").tag(BrainInstall.Source.npm)
                    Text("Homebrew").tag(BrainInstall.Source.homebrew)
                }
                .pickerStyle(.segmented)
                LabeledContent("HQ runs") {
                    Text(install.command).font(Theme.mono).textSelection(.enabled)
                        .accessibilityIdentifier("install-command")
                }
            } footer: {
                Text(
                    "It runs in your own login shell and gets \(install.origin). It never asks for your Mac's password."
                )
                .foregroundStyle(.secondary)
            }
        } action: {
            Button("Install") {
                model.install(install)
                dismiss()
            }
            .accessibilityIdentifier("install-brain")
        }
    }
}

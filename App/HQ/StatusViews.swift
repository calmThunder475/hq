import HQRuntime
import SwiftUI

/// DESIGN.md "Banners": under the toolbar, one sentence, its code and when it was last checked, and one button.
struct BannerRow: View {
    let banner: Banner
    let model: AppModel
    /// Nothing is wrong: a notice, or a pause the owner asked for.
    private var isQuiet: Bool { banner.informational || banner.isCalm }

    var body: some View {
        InlineMessage(
            symbol: isQuiet ? "info.circle.fill" : "exclamationmark.triangle.fill",
            tint: isQuiet ? Theme.info : Theme.brick, meaning: isQuiet ? "Notice" : "Problem"
        ) {
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.sentence).fixedSize(horizontal: false, vertical: true)
                Text("\(banner.code) · Last checked \(banner.checkedAt, format: .relative(presentation: .named))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } buttons: {
            if banner.fix == .runCanary {
                SelfTestControl(model: model, id: "banner-self-test")
            } else {
                Button(banner.fixTitle) { model.perform(banner.fix) }
            }
        }
        .accessibilityIdentifier("banner-\(banner.code)")
    }
}

/// First launch: "Your brains" until it is answered, then what HQ found.
struct FirstLaunchSheet: View {
    @Bindable var model: AppModel

    var body: some View {
        if let step = model.brainStep {
            BrainsStep(model: model, step: step)
        } else {
            ReadinessSheet(model: model)
        }
    }
}

/// The first-launch readiness sheet: the `doctor` checks HQ can make from inside the app, with **Run demo goal**
/// first, because it costs no quota.
struct ReadinessSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SetupPage(
            symbol: "checklist", title: "Getting HQ ready",
            words: Readiness.canRunRealWork(model.checks)
                ? "Everything real work needs is in place. Try the demo first: it uses no quota."
                : "The demo works now and uses no quota. Real goals wait until the lines marked below are fixed."
        ) {
            Section { ForEach(model.checks) { CheckRow(check: $0) } }
            if let result = model.selfTest {
                Section { SelfTestResultRow(result: result) { model.selfTest = nil } }
            }
        } leading: {
            Button("Check again") { Task { await model.recheck() } }
            if model.checks.contains(where: { $0.kind == .canary && !$0.passed })
                && model.checks.contains(where: { $0.kind == .claude && $0.passed })
            {
                SelfTestControl(model: model, id: "sheet-self-test")
            }
        } buttons: {
            Button("Not now") {
                model.defaults.set(true, forKey: AppModel.readinessSeenKey)
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("Run demo goal") { model.runDemo() }
                .mainButton()
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("run-demo")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("readiness-sheet")
    }
}

struct CheckRow: View {
    let check: ReadinessCheck

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: check.passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(check.passed ? Theme.good : Theme.brick)
                .accessibilityLabel(check.passed ? "Ready" : "Needs attention")
            VStack(alignment: .leading, spacing: 2) {
                Text(check.title).font(Theme.headline)
                Text(check.detail).font(Theme.mono).foregroundStyle(Theme.textMuted)
                    .lineLimit(1).truncationMode(.middle)
                if let fix = check.fix {
                    Text(fix).font(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("check-\(check.kind.rawValue)")
    }
}

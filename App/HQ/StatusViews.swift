import HQRuntime
import SwiftUI

/// DESIGN.md "Banners": full width under the toolbar, the code in mono, one sentence, a "last checked" time in
/// label style and one fix button. Never over the office.
struct BannerRow: View {
    let banner: Banner
    let model: AppModel
    /// Nothing is wrong: a notice, or a pause the owner asked for.
    private var isQuiet: Bool { banner.informational || banner.isCalm }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isQuiet ? "info.circle" : "exclamationmark.triangle.fill")
                .foregroundStyle(isQuiet ? Theme.info : Theme.brick)
            VStack(alignment: .leading, spacing: 2) {
                (Text(banner.code).font(Theme.mono) + Text("  ") + Text(banner.sentence).font(Theme.body))
                    .foregroundStyle(isQuiet ? Theme.ink : Theme.brick)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Last checked \(banner.checkedAt, format: .relative(presentation: .named))")
                    .font(Theme.label)
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer(minLength: 12)
            if banner.fix == .runCanary {
                SelfTestControl(model: model, id: "banner-self-test").controlSize(.small)
            } else {
                Button(banner.fixTitle) { model.perform(banner.fix) }.controlSize(.small)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(
            isQuiet ? Theme.surfaceRaised : Theme.bannerError,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .accessibilityElement(children: .contain)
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
        VStack(alignment: .leading, spacing: 16) {
            Text("Getting HQ ready").font(Theme.title)
            Text(
                Readiness.canRunRealWork(model.checks)
                    ? "Everything real work needs is in place. Try the demo first: it uses no quota."
                    : "The demo works now and uses no quota. Real goals wait until the lines marked below are fixed."
            )
            .font(Theme.body)
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(model.checks) { check in
                    CheckRow(check: check)
                    if check.id != model.checks.last?.id { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.separator))
            if let result = model.selfTest { SelfTestResultRow(result: result) { model.selfTest = nil } }
            HStack {
                Button("Check again") { Task { await model.recheck() } }
                if model.checks.contains(where: { $0.kind == .canary && !$0.passed })
                    && model.checks.contains(where: { $0.kind == .claude && $0.passed })
                {
                    SelfTestControl(model: model, id: "sheet-self-test")
                }
                Spacer()
                Button("Not now") {
                    model.defaults.set(true, forKey: AppModel.readinessSeenKey)
                    dismiss()
                }
                Button("Run demo goal") { model.runDemo() }
                    .mainButton()
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("run-demo")
            }
        }
        .padding(20)
        .frame(width: 560)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("readiness-sheet")
    }
}

struct CheckRow: View {
    let check: ReadinessCheck

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: check.passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(check.passed ? Theme.fern : Theme.brick)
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
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("check-\(check.kind.rawValue)")
    }
}

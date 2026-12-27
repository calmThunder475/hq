import HQModel
import HQRuntime
import SwiftUI

/// Settings → Usage: how much of the owner's Claude usage HQ leaves alone.
struct UsageSettings: View {
    let model: AppModel
    @State private var reserve = QuotaReserve()
    @State private var hasCeiling = false
    @State private var millions = 5.0
    @State private var recent: Int?
    @State private var meeting = 150_000
    private static let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1))

    var body: some View {
        Form {
            Section {
                Toggle("Keep part of my Claude usage for me", isOn: $reserve.isOn).accessibilityIdentifier("reserve-on")
                Picker("Keep for me", selection: $reserve.share) {
                    ForEach(QuotaReserve.shares, id: \.self) { Text($0.formatted(.percent)).tag($0) }
                }
                .disabled(!reserve.isOn)
                .accessibilityIdentifier("reserve-share")
                if let used = model.office?.usageWindow?.used {
                    LabeledContent("Used now, as Claude Code last said", value: used.formatted(.percent))
                }
            } footer: {
                note(
                    "When only your part is left, or Claude Code warns about the limit, HQ starts nothing new until "
                        + "the usage resets. Running work finishes, and you can always let it go on.")
            }
            Section {
                Toggle("Also stop at a number of tokens", isOn: $hasCeiling).disabled(!reserve.isOn)
                    .accessibilityIdentifier("ceiling-on")
                if hasCeiling {
                    TextField("Million tokens in 5 hours", value: $millions, format: Self.format)
                        .disabled(!reserve.isOn)
                        .accessibilityIdentifier("ceiling")
                }
                if let recent {
                    LabeledContent(
                        "HQ used in the last 5 hours",
                        value: "\(recent.formatted(.number.notation(.compactName))) tokens")
                }
            }
            Section("Decision meetings") {
                Picker("Most one meeting may use", selection: $meeting) {
                    ForEach(Set(Office.meetingBudgets + [meeting]).sorted(), id: \.self) {
                        Text("\($0.formatted()) tokens").tag($0)
                    }
                }
                .accessibilityIdentifier("meeting-budget")
                note("When it's used up, the CEO sends you what was said so far.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            reserve = model.office?.reserve ?? QuotaReserve()
            hasCeiling = reserve.ceiling != nil
            if let ceiling = reserve.ceiling { millions = Double(ceiling) / 1_000_000 }
            meeting = model.office?.meetingBudget ?? meeting
            recent = try? model.office?.recentTokens()
        }
        .onChange(of: hasCeiling) { setCeiling() }
        .onChange(of: millions) { setCeiling() }
        .onChange(of: meeting) {
            model.act("The setting couldn't be saved") { [meeting] in try $0.setMeetingBudget(meeting) }
        }
        .onChange(of: reserve) { model.setReserve(reserve) }
    }

    private func setCeiling() {
        reserve.ceiling = hasCeiling && millions > 0 ? Int(millions * 1_000_000) : nil
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.label).foregroundStyle(Theme.textMuted)
    }
}

extension AppModel {
    func setReserve(_ reserve: QuotaReserve) {
        guard let office, office.reserve != reserve else { return }
        act("That setting wasn't saved") { try await $0.setReserve(reserve) }
    }
}

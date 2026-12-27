import HQBuilding
import SwiftUI

/// Everything in the office that can be switched off, in groups (owner change 18). Nothing has to be earned or accepted.
struct OfficeItemsPage: View {
    let perks: Set<Perk>
    var set: (Perk, Bool) -> Void = { _, _ in }

    var body: some View {
        ScrollView { content }
            .background(Theme.surface)
            .accessibilityIdentifier("office-items")
    }

    /// The whole page: what the snapshot test renders.
    var content: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Office items").font(Theme.title).accessibilityAddTraits(.isHeader)
                Text("What you switch off leaves the office. Switch it on again and it comes back.")
                    .font(Theme.body).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Perk.Group.allCases, id: \.self) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.title).font(Theme.section).accessibilityAddTraits(.isHeader)
                    ForEach(group.perks) { perk in row(perk) }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ perk: Perk) -> some View {
        Toggle(isOn: Binding(get: { perks.contains(perk) }, set: { set(perk, $0) })) {
            VStack(alignment: .leading, spacing: 1) {
                Text(perk.title).font(Theme.body)
                Text(perk.detail).font(Theme.label).foregroundStyle(Theme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
        .accessibilityIdentifier("perk-\(perk.rawValue)")
    }
}

extension AppModel {
    func setItem(_ perk: Perk, _ isOn: Bool) {
        act("That wasn't changed") { try await $0.setPerk(perk, isOn) }
    }
}

import HQScene
import SwiftUI

/// What the keys and the camera are doing right now (⌥⌘M), for finding out why the owner can't move.
struct MoveState: View {
    let hall: HallModel

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 3) {
            ForEach(hall.report, id: \.name) { line in
                GridRow {
                    Text(line.name).font(Theme.label).foregroundStyle(Theme.textMuted)
                    Text(line.value).font(Theme.label.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("state-\(line.name)")
            }
        }
        .padding(12)
        .background(Theme.surfaceRaised, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.separator, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityIdentifier("move-state")
    }
}

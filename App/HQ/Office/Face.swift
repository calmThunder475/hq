import HQBuilding
import SwiftUI

/// An employee's own face beside their name (DESIGN.md, "Components"). It says nothing the name doesn't, so VoiceOver
/// skips it. Without the office there is none.
struct Face: View {
    /// A worker's id or a role, written either way: `tech-lead`, `tech_lead`, `tech-lead-2`.
    let who: String
    var size: CGFloat = 24
    @Environment(AppModel.self) private var model: AppModel?

    private var worker: Worker? {
        let key = Roster.key(who)
        return model?.building.flatMap { $0.workers[key] } ?? Roster[key].map { _ in Worker(role: key) }
    }

    var body: some View {
        if let model, let worker {
            Group {
                if let picture = model.hall.portrait(of: worker) {
                    Image(decorative: picture, scale: 1).resizable().interpolation(.high)
                } else {
                    Theme.surfaceRaised
                }
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
            .overlay(Circle().stroke(Theme.separator, lineWidth: 1))
            .accessibilityHidden(true)
            .task(id: "\(worker.role) \(worker.look) \(model.hall.state)") {
                await model.hall.drawPortrait(of: worker)
            }
        }
    }
}

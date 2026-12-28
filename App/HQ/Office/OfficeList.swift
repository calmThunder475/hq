import HQBuilding
import HQScene
import SwiftUI

/// Everyone by department, as words. VoiceOver and UI tests read the office through it, and it is the whole page when
/// 3D can't start.
struct OfficeList: View {
    let model: AppModel

    private var doing: [String: Doing] {
        _ = model.hall.picture
        return model.doing
    }

    var body: some View {
        if let building = model.building {
            let doing = doing
            VStack(alignment: .leading, spacing: 16) {
                ForEach(ZoneBadge.all(building, doing)) { badge in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(OfficeWords.summary(badge, in: building)).font(Theme.headline)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("zone-\(badge.id)")
                        ForEach(people(badge.id, building)) { worker in row(worker, doing[worker.id]) }
                    }
                }
                // Their names are hidden in the picture until the owner is near; here they always are.
                ForEach(model.hall.destinations.filter { $0.group == .rooms }) { place in
                    Button("Go to \(place.name)") { model.hall.go(to: place) }
                        .accessibilityIdentifier("place-\(place.id)")
                }
                ForEach(model.snapshot.items) { item in
                    Button("Waiting for you: \(item.title)") { model.open(item) }
                        .accessibilityIdentifier("parcel-\(item.id)")
                }
                ForEach(model.scene.wall) { goal in
                    Button("Shipped: \(goal.title)") { model.openReport(goal.id) }
                        .accessibilityIdentifier("card-\(goal.id)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func people(_ zone: String, _ building: Building) -> [Worker] {
        (building.seats[zone] ?? []).compactMap { $0.flatMap { building.workers[$0] } }
    }

    private func row(_ worker: Worker, _ doing: Doing?) -> some View {
        let status = OfficeWords.status(doing)
        return Button {
            model.hall.choose(worker.id)
        } label: {
            Label {
                Text("\(OfficeWords.name(of: worker, in: model.names)), \(status.word)").font(Theme.body)
            } icon: {
                Image(systemName: status.symbol).foregroundStyle(status.tint)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("worker-\(worker.id)")
    }
}

import HQBuilding
import HQScene
import SwiftUI

/// The names over the picture (owner change 22): one badge for each department, the names of places when they're asked for,
/// and tags over the heads of the few who need one. Small glass capsules that keep their size on screen.
struct OfficeOverlay: View {
    let model: AppModel

    var body: some View {
        GeometryReader { frame in
            // Every new picture moves them along with it.
            if model.hall.picture >= 0, let stage = model.hall.stage {
                let overlay = stage.overlay(frame.size, model.hall.labels)
                Group {
                    // One container draws all the glass in one go. No spacing: labels that come close don't flow together.
                    GlassEffectContainer(spacing: 0) {
                        ZStack {
                            ForEach(overlay.badges) { item in
                                ZoneLabel(item: item, building: stage.crowd.building)
                                    .glassEffect(.regular, in: .capsule).opacity(item.strength)
                                    .position(x: item.frame.midX, y: item.frame.midY)
                            }
                            ForEach(overlay.tags.filter(\.isAside)) { item in
                                Path { path in
                                    path.move(to: CGPoint(x: item.frame.midX, y: item.frame.midY))
                                    path.addLine(to: item.head)
                                }
                                .stroke(.secondary, lineWidth: 1)
                            }
                            ForEach(overlay.tags) { item in
                                PersonTag(tag: item).glassEffect(.regular, in: .capsule).opacity(item.strength)
                                    .position(x: item.frame.midX, y: item.frame.midY)
                            }
                        }
                    }
                    // Glass shifts the colours of what is on it, and orange has to stay orange: the signs lie over it all.
                    ForEach(overlay.badges.filter { ($0.badge?.waiting ?? 0) > 0 }) { item in
                        ZoneLabel(item: item, building: stage.crowd.building, isSign: true)
                            .position(x: item.frame.midX, y: item.frame.midY)
                    }
                }
                .allowsHitTesting(false)
                ForEach(overlay.tags.filter { $0.needsYou || $0.mark == .stuck }) { item in
                    sign(item).position(x: item.frame.midX, y: item.frame.midY)
                }
            }
        }
    }

    /// The tag of someone who waits is a button: it opens what they brought.
    @ViewBuilder private func sign(_ tag: Stage.Overlay.Tag) -> some View {
        if tag.needsYou {
            Button {
                model.openWaiting(of: tag.id)
            } label: {
                PersonTag(tag: tag, isSign: true).contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .help(tag.more > 0 ? "Open the Inbox" : "Open what they need from you")
        } else {
            PersonTag(tag: tag, isSign: true).allowsHitTesting(false)
        }
    }
}

/// A department's symbol and name, how many work and how many wait for the owner. Zero isn't said. A place has only its name.
struct ZoneLabel: View {
    let item: Stage.Overlay.Badge
    let building: Building
    /// Only its sign, in its place; otherwise all but the sign.
    var isSign = false

    var body: some View {
        HStack(spacing: 0) {
            if let badge = item.badge {
                Image(systemName: OfficeWords.symbol(of: badge.id, in: building)).frame(width: 18)
                    .padding(.trailing, 5).opacity(isSign ? 0 : 1)
            }
            Text(item.name).opacity(isSign ? 0 : 1)
            if let badge = item.badge {
                if badge.working > 0 {
                    Text("\(badge.working) working").fontWeight(.regular).padding(.leading, 8).opacity(isSign ? 0 : 1)
                }
                if badge.waiting > 0 {
                    NeedsYouSymbol().frame(width: 15).padding(.leading, 8).padding(.trailing, 4).opacity(isSign ? 1 : 0)
                    Text("\(badge.waiting) waiting").opacity(isSign ? 0 : 1)
                }
            }
        }
        .font(.subheadline.weight(.semibold).monospacedDigit())
        .lineLimit(1)
        .frame(width: item.frame.width, height: item.frame.height)
    }
}

/// Over someone's head: "Needs you: Tech lead", a name, or a state alone. Never colour alone.
struct PersonTag: View {
    let tag: Stage.Overlay.Tag
    /// Only the sign that has a colour of its own; otherwise all but that.
    var isSign = false

    var body: some View {
        HStack(spacing: 4) {
            if let mark = tag.mark { symbol(mark).frame(width: 15) }
            if let name = tag.name {
                Text(Stage.words(tag.mark, name, tag.more)).opacity(isSign ? 0 : 1)
            }
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .frame(width: tag.frame.width, height: tag.frame.height)
    }

    @ViewBuilder private func symbol(_ mark: Doing.Mark) -> some View {
        switch mark {
        case .waiting: NeedsYouSymbol().opacity(isSign ? 1 : 0)
        case .stuck: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).opacity(isSign ? 1 : 0)
        case .asleep: Image(systemName: "zzz").opacity(isSign ? 0 : 1)
        case .unknown: Image(systemName: "questionmark").foregroundStyle(.secondary).opacity(isSign ? 0 : 1)
        }
    }
}

extension AppModel {
    /// What the "!" over someone's head opens: the very card they brought; the Inbox when there is none.
    func openWaiting(of worker: String) {
        let brought = hall.stage?.doing[worker]?.parcel ?? doing[worker]?.parcel
        let mine = snapshot.items.first { $0.id == brought } ?? snapshot.items.first { Roster.key($0.role) == worker }
        if let mine { return open(mine) }
        openWaiting()
    }
}

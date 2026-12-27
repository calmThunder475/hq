import HQBuilding
import HQScene
import SwiftUI

/// The badges beside each floor and the marks over people's heads, in the app's own style. They never glow.
struct OfficeOverlay: View {
    let model: AppModel
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { frame in
            // Every new picture moves them along with it.
            if model.hall.picture >= 0, let stage = model.hall.stage {
                let overlay = stage.overlay(frame.size, badgesShown: model.hall.showsBadges)
                ForEach(overlay.badges) { item in
                    Group {
                        if let badge = item.badge {
                            ZoneBadgeView(
                                badge: badge, name: item.name, building: stage.crowd.building, contrast: contrast)
                        } else {
                            ZoneNameView(name: item.name, contrast: contrast)
                        }
                    }
                    .position(x: item.frame.midX, y: item.frame.midY)
                }
                ForEach(overlay.marks.filter(\.isAside)) { item in
                    Path { path in
                        path.move(to: CGPoint(x: item.frame.midX, y: item.frame.midY))
                        path.addLine(to: item.head)
                    }
                    .stroke(.black.opacity(0.45), lineWidth: 1)
                }
                ForEach(overlay.marks) { item in
                    MarkView(mark: item.sign.mark, size: item.frame.width, contrast: contrast)
                        .position(x: item.frame.midX, y: item.frame.midY)
                }
            }
        }
    }
}

struct Hexagon: SwiftUI.Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for corner in 0..<6 {
                let angle = Double(corner) * .pi / 3 - .pi / 2
                let point = CGPoint(
                    x: rect.midX + cos(angle) * rect.width / 2, y: rect.midY + sin(angle) * rect.height / 2)
                if corner == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
        }
    }
}

/// A zone where nobody has a desk carries only its name.
struct ZoneNameView: View {
    let name: [String]
    var contrast = ColorSchemeContrast.standard

    var body: some View {
        Text(name.joined(separator: ", "))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(ZoneBadgeView.ink)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(.white, in: .rect(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(contrast == .increased ? .black : .black.opacity(0.14), lineWidth: 1)
            )
            .fixedSize()
    }
}

/// One plate for a zone: its icon and name, how many are busy there, and an amber part when some of them wait for the owner.
struct ZoneBadgeView: View {
    let badge: ZoneBadge
    var name: [String] = []
    let building: Building
    var contrast = ColorSchemeContrast.standard

    private var edge: Color { contrast == .increased ? .black : .black.opacity(0.14) }

    var body: some View {
        HStack(spacing: -5) {
            Image(systemName: OfficeWords.symbol(of: badge.id, in: building))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 34, height: 36)
                .background(.white, in: Hexagon())
                .overlay(Hexagon().stroke(edge, lineWidth: 1))
                .zIndex(1)
            HStack(spacing: 0) {
                if !name.isEmpty {
                    VStack(alignment: .leading, spacing: 0) { ForEach(name, id: \.self) { Text($0) } }
                        .foregroundStyle(Self.ink).padding(.leading, 9)
                }
                Text("\(badge.busy)").foregroundStyle(name.isEmpty ? Self.ink : accent)
                    .padding(.leading, 9).padding(.trailing, 7)
                if badge.waiting > 0 {
                    Text("! \(badge.waiting)").foregroundStyle(Self.ink)
                        .padding(.horizontal, 6)
                        .frame(maxHeight: .infinity)
                        .background(Self.waiting)
                }
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .frame(height: name.count > 1 ? 30 : 20)
            .background(.white)
            .clipShape(.rect(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(edge, lineWidth: 1))
        }
        .fixedSize()
    }

    private var accent: Color { building.department(of: badge.id).map { Color(cgColor: $0.accent) } ?? Self.ink }

    static let ink = Color(red: 0.118, green: 0.102, blue: 0.114)
    /// DESIGN.md's sign-waiting, #FFAE2E.
    static let waiting = Color(red: 1, green: 0.682, blue: 0.18)
}

/// A state over someone's head: never smaller than 18 points, never colour alone.
struct MarkView: View {
    let mark: Doing.Mark
    let size: CGFloat
    var contrast = ColorSchemeContrast.standard

    var body: some View {
        content
            .frame(width: size, height: size)
            .background(mark == .waiting ? ZoneBadgeView.waiting : .white, in: .circle)
            .overlay(Circle().stroke(contrast == .increased ? .black : .black.opacity(0.14), lineWidth: 1))
    }

    @ViewBuilder private var content: some View {
        switch mark {
        case .waiting:
            Text("!").font(.system(size: size * 0.7, weight: .heavy)).foregroundStyle(ZoneBadgeView.ink)
        case .stuck:
            Image(systemName: "cloud.fill").font(.system(size: size * 0.5))
                .foregroundStyle(Color(red: 0.94, green: 0.32, blue: 0.24))
        case .asleep:
            Image(systemName: "zzz").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(ZoneBadgeView.ink)
        case .unknown:
            Text("?").font(.system(size: size * 0.65, weight: .bold)).foregroundStyle(.gray)
        }
    }
}

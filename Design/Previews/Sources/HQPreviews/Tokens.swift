// HQ design tokens for the M0 previews. Values are copied from DESIGN.md's front matter.
// In M1 these move into the app target (asset catalog + DesignTokens.swift) with a token test.
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

/// Panel tokens (`colors.*` in DESIGN.md), one set per appearance.
struct Theme: Sendable {
    let primary, onPrimary, surface, raised, text, muted, separator, accent, error, info: Color
    let needsYouRow, bannerError, selectedRow: Color

    static let light = Theme(
        primary: Color(hex: 0x3F7A47), onPrimary: .white, surface: Color(hex: 0xF6F4F0),
        raised: .white, text: Color(hex: 0x1E1A1D), muted: Color(hex: 0x6E6660),
        separator: Color(hex: 0xE2DDD5), accent: Color(hex: 0x9A6110), error: Color(hex: 0xA63A2C),
        info: Color(hex: 0x3E6E99), needsYouRow: Color(hex: 0xFBF1DF), bannerError: Color(hex: 0xF7E4E0),
        selectedRow: Color(hex: 0xE4EDE3)
    )
    static let dark = Theme(
        primary: Color(hex: 0x6FAE63), onPrimary: Color(hex: 0x1E1A1D), surface: Color(hex: 0x1F1C1B),
        raised: Color(hex: 0x2A2624), text: Color(hex: 0xF2EDE6), muted: Color(hex: 0xA39A92),
        separator: Color(hex: 0x3A3431), accent: Color(hex: 0xE8A33D), error: Color(hex: 0xEE8172),
        info: Color(hex: 0x7FA9D1), needsYouRow: Color(hex: 0x3A2E1C), bannerError: Color(hex: 0x3D2421),
        selectedRow: Color(hex: 0x2C3A2B)
    )
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.light }
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Picks the theme from the colour scheme, so a preview in dark mode gets the dark tokens.
public struct Themed<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View {
        content.environment(\.theme, scheme == .dark ? .dark : .light)
    }
}

/// Type scale (`typography.*`): SF Pro and SF Mono with tabular numbers.
enum HQFont {
    static let title = Font.system(size: 22, weight: .semibold)
    static let section = Font.system(size: 15, weight: .semibold)
    static let headline = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 13)
    static let label = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 11, design: .monospaced).monospacedDigit()
}

/// Spacing (`spacing.*`) and radii (`rounded.*`).
enum Space { static let xs: CGFloat = 4, sm: CGFloat = 8, md: CGFloat = 12, lg: CGFloat = 16, xl: CGFloat = 24 }
enum Radius { static let sm: CGFloat = 4, md: CGFloat = 6, lg: CGFloat = 10 }

/// The status map from DESIGN.md: every state has a colour, an icon and a word.
enum WorkState: String, CaseIterable, Sendable {
    case working = "Working", waiting = "Waiting for you", review = "In review", stuck = "Stuck"
    case asleep = "Asleep", paused = "Paused", done = "Done", unknown = "Unknown"

    var symbol: String {
        switch self {
        case .working: "circle.fill"
        case .waiting: "exclamationmark.circle.fill"
        case .review: "eye"
        case .stuck: "exclamationmark.triangle.fill"
        case .asleep: "moon.zzz.fill"
        case .paused: "pause.circle"
        case .done: "checkmark.circle.fill"
        case .unknown: "questionmark.circle"
        }
    }

    func color(_ t: Theme) -> Color {
        switch self {
        case .working: t.primary
        case .waiting: t.accent
        case .stuck: t.error
        case .asleep: t.info
        case .done: t.primary
        case .review, .paused, .unknown: t.muted
        }
    }
}

/// A state shown as icon + word, never colour alone.
struct StateLabel: View {
    @Environment(\.theme) private var t
    let state: WorkState
    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: state.symbol)
                .font(.system(size: state == .working ? 7 : 11, weight: .semibold))
            Text(state.rawValue).font(HQFont.label)
        }
        .foregroundStyle(state.color(t))
    }
}

/// Button styles drawn in SwiftUI so they also render outside an app (ImageRenderer).
struct PrimaryButton: ButtonStyle {
    @Environment(\.theme) private var t
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(HQFont.headline)
            .padding(.horizontal, Space.md).padding(.vertical, 5)
            .background(t.primary, in: RoundedRectangle(cornerRadius: Radius.md))
            .foregroundStyle(t.onPrimary)
            .fixedSize()
    }
}

struct SecondaryButton: ButtonStyle {
    @Environment(\.theme) private var t
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(HQFont.body)
            .padding(.horizontal, Space.md).padding(.vertical, 5)
            .background(t.raised, in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).stroke(t.separator))
            .foregroundStyle(destructive ? t.error : t.text)
            .fixedSize()
    }
}

/// Hairline divider in the separator colour.
struct Hairline: View {
    @Environment(\.theme) private var t
    var body: some View { Rectangle().fill(t.separator).frame(height: 1) }
}

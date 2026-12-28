import SwiftUI

/// macOS's own colours and text styles by the names HQ's views use, so they follow the system: light, dark, Increase
/// Contrast and the text size. Only the accent is HQ's: the icon's teal (DESIGN.md, "Colors").
enum Theme {
    static let surface = Color(nsColor: .windowBackgroundColor)
    /// Behind code, logs and commands.
    static let surfaceRaised = Color(nsColor: .quaternarySystemFill)
    static let ink = Color.primary
    static let textMuted = Color.secondary
    static let separator = Color(nsColor: .separatorColor)
    static let accent = Color("AccentColor")
    /// Done, passed, ready.
    static let good = Color.green
    /// Waits for the owner.
    static let lamp = Color.orange
    static let brick = Color.red
    static let info = Color.blue
    /// Words that say something went wrong: the system's red, darker or lighter until it reads well.
    static let trouble = Color.red.mix(with: .primary, by: 0.3)
    /// Words that lead somewhere, in the accent; lighter on dark, where the accent itself is too dim to read.
    static let link = Color("AccentText")

    static let title = Font.title.weight(.semibold)
    static let section = Font.title3.weight(.semibold)
    static let headline = Font.headline
    static let body = Font.body
    static let label = Font.subheadline
    static let mono = Font.subheadline.monospaced()
}

/// A button inside a line of text.
struct TextButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(Theme.link).opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle()).pointerStyle(.link)
    }
}

extension View {
    /// The one prominent button of a page; on a page with several cards, of the first card.
    func mainButton() -> some View { modifier(MainButton()) }
}

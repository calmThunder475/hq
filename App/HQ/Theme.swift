import SwiftUI

/// DESIGN.md's panel tokens (Assets.xcassets holds the light and dark values) and its type scale.
enum Theme {
    static let surface = Color("Surface")
    static let surfaceRaised = Color("SurfaceRaised")
    static let ink = Color("Ink")
    static let textMuted = Color("TextMuted")
    static let separator = Color("Separator")
    static let fern = Color("Fern")
    static let onFern = Color("OnFern")
    static let lamp = Color("Lamp")
    static let brick = Color("Brick")
    static let info = Color("Info")
    static let needsYouRow = Color("NeedsYouRow")
    static let bannerError = Color("BannerError")

    static let title = Font.system(size: 22, weight: .semibold)
    static let section = Font.system(size: 15, weight: .semibold)
    static let headline = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 13)
    static let label = Font.system(size: 11, weight: .medium)
    static let mono = Font.system(size: 11, design: .monospaced).monospacedDigit()
}

extension View {
    /// The one prominent button of a view. In dark appearance fern is bright, so its words are ink (DESIGN.md, "Colors").
    func mainButton() -> some View { buttonStyle(MainButton()) }
}

/// The system's prominent button; only the words' colour is HQ's, and that has to be set on the label itself.
private struct MainButton: PrimitiveButtonStyle {
    @Environment(\.appearsActive) private var isActive
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            configuration.trigger()
        } label: {
            // In a window behind others the button is grey, with ordinary words on it.
            configuration.label.foregroundStyle(
                (isActive ? Theme.onFern : Theme.ink).opacity(isEnabled ? 1 : 0.5))
        }
        .buttonStyle(.borderedProminent)
    }
}

/// A button that is only words, in fern: the system's link style is blue, and blue means information here.
struct TextButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.fern.opacity(!isEnabled ? 0.5 : configuration.isPressed ? 0.7 : 1))
            .contentShape(Rectangle())
            .pointerStyle(.link)
    }
}

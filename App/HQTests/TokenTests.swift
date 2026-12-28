import AppKit
import SwiftUI
import Testing

@testable import HQ

/// Everything but the accent is the system's own colour (DESIGN.md, "Colors").
@Suite("Colour tokens")
@MainActor
struct TokenTests {
    static let design = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../DESIGN.md")
        .standardizedFileURL

    private func accent(_ look: NSAppearance.Name) throws -> NSColor {
        let colour = try #require(NSColor(named: "AccentColor")), appearance = try #require(NSAppearance(named: look))
        var plain: NSColor?
        appearance.performAsCurrentDrawingAppearance { plain = colour.usingColorSpace(.sRGB) }
        return try #require(plain)
    }

    @Test func theAccentIsTheIconsTeal() throws {
        let design = try String(contentsOf: Self.design, encoding: .utf8)
        for (look, token) in [(NSAppearance.Name.aqua, "primary"), (.darkAqua, "primary-dark")] {
            let teal = try accent(look)
            let hex = [teal.redComponent, teal.greenComponent, teal.blueComponent]
                .map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
            #expect(design.contains("  \(token): \"#\(hex)\""), "\(token) is #\(hex)")
        }
        #expect(Bundle.main.infoDictionary?["NSAccentColorName"] as? String == "AccentColor")
    }

    /// White words on it, as the system puts on a prominent button.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func wordsOnTheAccentAreClear(look: NSAppearance.Name) throws
    {
        func part(_ value: CGFloat) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let teal = try accent(look)
        let light =
            0.2126 * part(teal.redComponent) + 0.7152 * part(teal.greenComponent) + 0.0722 * part(teal.blueComponent)
        #expect(1.05 / (light + 0.05) >= 4.5)
    }

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let view = VStack(alignment: .leading, spacing: 12) {
            Button("Approve plan") {}.mainButton()
            Button("Not yet") {}.mainButton().disabled(true)
            Toggle("Celebration", isOn: .constant(true)).toggleStyle(.switch)
        }
        .padding(16).background(Theme.surface)
        // Without a window the controls look as they do in the window in front.
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(picture.representation(using: .png, properties: [:]))
            .write(to: folder.appending(path: "accent-\(dark ? "dark" : "light").png"))
    }
}

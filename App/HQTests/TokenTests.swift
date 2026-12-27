import AppKit
import SwiftUI
import Testing

@testable import HQ

private struct Catalog: Decodable {
    struct Entry: Decodable {
        let appearances: [[String: String]]?
        let color: Paint
    }
    struct Paint: Decodable { let components: [String: String] }
    let colors: [Entry]
}

/// The asset catalog holds the colours DESIGN.md names, in light, dark and Increase Contrast.
@Suite("Colour tokens")
@MainActor
struct TokenTests {
    /// DESIGN.md's name, ours, and the dark value's place in the sentence that lists them.
    static let names = [
        "primary": "Fern", "surface": "Surface", "surface-raised": "SurfaceRaised", "text": "Ink",
        "text-muted": "TextMuted", "separator": "Separator", "accent": "Lamp", "error": "Brick", "info": "Info",
    ]
    static let design = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../DESIGN.md")
        .standardizedFileURL

    private func hex(_ name: String, _ look: NSAppearance.Name) throws -> String {
        let colour = try #require(NSColor(named: name)), appearance = try #require(NSAppearance(named: look))
        var text = ""
        appearance.performAsCurrentDrawingAppearance {
            guard let plain = colour.usingColorSpace(.sRGB) else { return }
            text = [plain.redComponent, plain.greenComponent, plain.blueComponent]
                .map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
        }
        return text
    }

    private func first(_ pattern: String, in text: String) -> String? {
        guard let match = try? Regex(pattern).firstMatch(in: text), match.output.count > 1 else { return nil }
        return match.output[1].substring.map(String.init)
    }

    @Test func theCatalogIsWhatDesignSays() throws {
        let design = try String(contentsOf: Self.design, encoding: .utf8)
        let dark = try #require(design.range(of: "**Panel tokens in dark appearance**"))
        let after = String(design[dark.lowerBound...].prefix(900))
        for (token, ours) in Self.names {
            #expect(try hex(ours, .aqua) == first("  \(token): \"#([0-9A-F]{6})\"", in: design), "\(token), light")
            #expect(try hex(ours, .darkAqua) == first("`\(token)`[^#;]* #([0-9A-F]{6})", in: after), "\(token), dark")
        }
        #expect(try hex("AccentColor", .aqua) == hex("Fern", .aqua))
        #expect(try hex("NeedsYouRow", .aqua) == "FBF1DF" && hex("BannerError", .darkAqua) == "3D2421")
    }

    /// Without this in the build, buttons and switches take the system's blue.
    @Test func theAppsAccentIsFern() throws {
        #expect(Bundle.main.infoDictionary?["NSAccentColorName"] as? String == "AccentColor")
    }

    /// Read from the catalog: a test can't turn Increase Contrast on, and naming that appearance gives the plain colours.
    @Test func increaseContrastHasDarkerLinesAndNoTints() throws {
        func contrast(_ name: String) throws -> [String] {
            let file = Self.design.deletingLastPathComponent()
                .appending(path: "App/HQ/Assets.xcassets/\(name).colorset/Contents.json")
            return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file)).colors
                .filter { $0.appearances?.contains { $0["appearance"] == "contrast" } == true }
                .map { entry in
                    ["red", "green", "blue"].compactMap { entry.color.components[$0]?.dropFirst(2) }.joined()
                }
        }
        #expect(try contrast("Separator") == ["6E6660", "A39A92"])
        let surface = [try hex("Surface", .aqua), try hex("Surface", .darkAqua)]
        #expect(try contrast("NeedsYouRow") == surface && contrast("BannerError") == surface)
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

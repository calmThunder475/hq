import AppKit
import HQRuntime
import SwiftUI
import Testing

@testable import HQ

/// Owner change 17: HQ's own icon, in the built app, its About window and the menu bar.
@Suite("The app's icon")
@MainActor
struct IconTests {
    @Test func theBuiltAppNamesItsIconAndHasIt() throws {
        let app = Bundle.main
        #expect(app.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "AppIcon")
        let file = try #require(app.object(forInfoDictionaryKey: "CFBundleIconFile") as? String)
        #expect(app.url(forResource: file, withExtension: "icns") != nil)
        #expect(app.url(forResource: "Assets", withExtension: "car") != nil)
    }

    @Test func theMenuBarsImageTakesTheMenuBarsColour() async throws {
        let image = try #require(NSImage(named: "MenuBar"))
        #expect(image.isTemplate && image.size == CGSize(width: 18, height: 18))
        for dark in [false, true] {
            let model = AppModel()
            model.snapshot.items = [OwnerItem(id: "q", kind: .question, goal: "g", role: "ceo", title: "Which colour?")]
            _ = try await Picture.draw(
                MenuBarLabel(model: model), "menu-bar-icon", CGSize(width: 60, height: 24), dark: dark)
        }
    }

    /// The CEO's amber dot on the teal tile is in the About window: it isn't macOS's blank icon.
    @Test func theAboutWindowShowsIt() async throws {
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        BuildInfo.showAbout()
        let window = try #require(NSApp.windows.first { $0.isVisible && !before.contains(ObjectIdentifier($0)) })
        defer { window.close() }
        let view = try #require(window.contentView)
        // macOS reads an app's icon in the background and draws a blank one until it has it.
        var picture: NSBitmapImageRep?, found = (amber: 0, teal: 0)
        for _ in 0..<40 where found.amber <= 20 || found.teal <= 200 {
            try await Task.sleep(for: .milliseconds(250))
            let next = try #require(Self.sharpPicture(view.bounds.size))
            view.cacheDisplay(in: view.bounds, to: next)
            (picture, found) = (next, Self.colours(in: next))
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(picture?.representation(using: .png, properties: [:])).write(
            to: folder.appending(path: "about.png"))
        #expect(found.amber > 20 && found.teal > 200, "amber \(found.amber), teal \(found.teal)")
    }

    /// Two dots a point whatever screen is attached: on a plain one the amber dot is too small to count.
    private static func sharpPicture(_ size: CGSize) -> NSBitmapImageRep? {
        let picture = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0)
        picture?.size = size
        return picture
    }

    private static func colours(in picture: NSBitmapImageRep) -> (amber: Int, teal: Int) {
        var amber = 0, teal = 0
        for x in 0..<picture.pixelsWide {
            for y in 0..<picture.pixelsHigh {
                guard let dot = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), dot.alphaComponent > 0.9 else {
                    continue
                }
                let (red, green, blue) = (dot.redComponent, dot.greenComponent, dot.blueComponent)
                if red > 0.9, (0.6...0.8).contains(green), blue < 0.4 { amber += 1 }
                if red < 0.2, green > red + 0.1, blue > red + 0.1 { teal += 1 }
            }
        }
        return (amber, teal)
    }
}

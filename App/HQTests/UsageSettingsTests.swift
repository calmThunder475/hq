import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

@Suite("Usage settings")
@MainActor
struct UsageSettingsTests {
    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let model = AppModel()
        var banner = Banner(
            code: "HQ-USAGE-001",
            sentence: "HQ keeps the rest of your Claude usage for you. 83% is used. New work starts again at 4:00 PM. "
                + "Running work carries on.", checkedAt: Date(), fix: .workAnyway)
        banner.isCalm = true
        let view = VStack {
            BannerRow(banner: banner, model: model).padding(16)
            UsageSettings(model: model)
        }
        .background(Theme.surface)
        _ = try await Picture.draw(view, "usage-settings", CGSize(width: 640, height: 420), dark: dark)
        #expect(banner.reason == "HQ keeps the rest of your Claude usage for you")
    }
}

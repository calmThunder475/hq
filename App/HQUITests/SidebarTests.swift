import XCTest

/// Trial-run findings 8 and 13: a banner made the split view taller than the window, which put the sidebar's rows
/// above it. They existed all along, so these tests check where the rows are, not only that they exist.
final class SidebarTests: HQUITestCase {
    static let sections = ["Office", "Task board", "Inbox", "Reports", "Usage"]

    @MainActor
    func assertEverySection(_ app: XCUIApplication, _ when: String, line: UInt = #line) {
        let window = app.windows["main"]
        let sidebar = app.outlines["sidebar"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5), "no sidebar \(when)", line: line)
        let top = window.toolbars.firstMatch.frame.maxY
        var previous = top
        for section in Self.sections {
            let row = sidebar.staticTexts[section]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(section) isn't listed \(when)", line: line)
            XCTAssertGreaterThanOrEqual(row.frame.minY, previous - 1, "\(section) is out of place \(when)", line: line)
            XCTAssertLessThanOrEqual(row.frame.maxY, window.frame.maxY, "\(section) is cut off \(when)", line: line)
            previous = row.frame.maxY
        }
        let split = window.splitGroups.firstMatch.frame
        XCTAssertLessThanOrEqual(
            split.height, window.frame.height + 1, "the content outgrew the window \(when)", line: line)
        let shot = XCTAttachment(screenshot: window.screenshot())
        shot.name = "Sidebar \(when)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func closeReadiness(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.buttons["Not now"].click()
        XCTAssertTrue(app.buttons["run-demo"].waitForNonExistence(timeout: 5))
    }

    /// First launch with the banner up, the readiness sheet open and closed, a running goal, a short window.
    @MainActor
    func testEverySectionStaysListedFromFirstLaunchToARunningGoal() throws {
        let app = launch(claude: Self.standIn)
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["banner-HQ-CANARY-006"].waitForExistence(timeout: 10))
        assertEverySection(app, "at first launch, behind the readiness sheet")
        closeReadiness(app)
        assertEverySection(app, "after the readiness sheet")
        app.menuBars.menuBarItems["HQ"].click()
        app.menuItems["Readiness…"].click()
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 5))
        assertEverySection(app, "with the readiness sheet opened again")
        app.buttons["run-demo"].click()
        app.outlines["sidebar"].staticTexts["Inbox"].click()
        XCTAssertTrue(app.buttons["allow-once"].firstMatch.waitForExistence(timeout: 20), "the demo goal is running")
        assertEverySection(app, "while a goal runs")
        let window = app.windows["main"]
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
        corner.click(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: -600, dy: -500)))
        XCTAssertLessThan(window.frame.height, 700, "the window got short")
        assertEverySection(app, "in a short window")
    }

    @MainActor
    func testHidingAndShowingTheSidebarKeepsEverySection() throws {
        let app = launch(claude: Self.standIn)
        closeReadiness(app)
        let view = app.menuBars.menuBarItems["View"]
        func choose(_ title: String) {
            view.click()
            let item = view.menuItems[title]
            XCTAssertTrue(item.waitForExistence(timeout: 3), "the View menu offers \(title)")
            item.click()
        }
        for _ in 1...2 {
            choose("Hide Sidebar")
            XCTAssertTrue(app.outlines["sidebar"].waitForNonExistence(timeout: 5))
            choose("Show Sidebar")
            assertEverySection(app, "after hiding and showing it")
        }
        app.toolbars.buttons["Hide Sidebar"].click()
        XCTAssertTrue(app.outlines["sidebar"].waitForNonExistence(timeout: 5))
        choose("Show Sidebar")
        assertEverySection(app, "after the toolbar hid it")
    }

    /// With the sidebar hidden, ⌘1 to ⌘5 and the View menu still reach every page.
    @MainActor
    func testEveryPageOpensFromTheKeyboardAndTheViewMenu() throws {
        let app = launch(claude: Self.standIn)
        closeReadiness(app)
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.outlines["sidebar"].waitForNonExistence(timeout: 5))
        func shows(_ section: String) -> Bool {
            let title = NSPredicate(format: "title == %@", section)
            return app.windows.matching(title).firstMatch.waitForExistence(timeout: 5)
        }
        for (index, section) in Self.sections.enumerated().reversed() {
            app.typeKey(String(index + 1), modifierFlags: .command)
            XCTAssertTrue(shows(section), "⌘\(index + 1) opens \(section)")
        }
        let view = app.menuBars.menuBarItems["View"]
        for section in Self.sections {
            view.click()
            view.menuItems[section].click()
            XCTAssertTrue(shows(section), "View → \(section)")
        }
    }
}

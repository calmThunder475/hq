import XCTest

/// Trial-run findings 9 to 12: the way out of "New work waits until the self-test passes", on every page.
final class SelfTestTests: HQUITestCase {
    @MainActor
    func ready() -> XCUIApplication {
        let app = launch(claude: Self.standIn)
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.buttons["Not now"].click()
        return app
    }

    @MainActor
    func confirm(_ app: XCUIApplication) {
        let dialog = app.windows["main"].sheets.firstMatch
        XCTAssertTrue(dialog.buttons["Run self-test"].waitForExistence(timeout: 5), "it asks before using quota")
        dialog.buttons["Run self-test"].click()
    }

    @MainActor
    func testTheBannerOffersTheSelfTestOnEveryPageAndTheOfficeIsCentred() throws {
        let app = ready()
        XCTAssertTrue(app.buttons["office-self-test"].waitForExistence(timeout: 5), "right where the Office says so")
        let window = app.windows["main"]
        let banner = app.descendants(matching: .any)["banner-HQ-CANARY-006"]
        let sentence = banner.staticTexts.matching(NSPredicate(format: "value CONTAINS 'Claude Code 9.9.9 is new'"))
        XCTAssertTrue(sentence.firstMatch.exists)
        let title = app.staticTexts["Work is paused"]
        XCTAssertTrue(title.exists, "the empty state says so, without the whole warning")
        let middle = (banner.frame.maxY + window.frame.maxY) / 2
        let content = title.frame.union(app.buttons["office-self-test"].frame)
        XCTAssertEqual(content.midY, middle, accuracy: 60, "centred in the content area")
        for key in 1...5 {
            app.typeKey(String(key), modifierFlags: .command)
            let button = app.buttons["banner-self-test"]
            XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isHittable, "page \(key)")
        }
    }

    @MainActor
    func testTheSelfTestShowsThatItRunsAndHowItEnded() throws {
        let app = ready()
        app.buttons["office-self-test"].click()
        confirm(app)
        XCTAssertTrue(app.descendants(matching: .any)["self-test-running"].firstMatch.waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["banner-self-test"].exists, "no second start while it runs")
        let result = app.staticTexts["self-test-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 60))
        XCTAssertTrue((result.value as? String ?? "").hasPrefix("The self-test failed"), "the stand-in can't pass")
        XCTAssertTrue(app.descendants(matching: .any)["banner-HQ-CANARY-004"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTheReadinessSheetsSelfTestAsksAndReportsToo() throws {
        let app = launch(claude: Self.standIn)
        let button = app.buttons["sheet-self-test"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.click()
        let sheet = app.windows["main"].sheets.firstMatch
        let dialog = sheet.sheets.firstMatch
        XCTAssertTrue(dialog.buttons["Run self-test"].waitForExistence(timeout: 5), "it asks over the sheet")
        dialog.buttons["Run self-test"].click()
        XCTAssertTrue(sheet.descendants(matching: .any)["self-test-running"].waitForExistence(timeout: 3))
        XCTAssertTrue(sheet.staticTexts["self-test-result"].waitForExistence(timeout: 60))
    }

    @MainActor
    func testAGoalGivenWhileWorkWaitsSaysItIsQueued() throws {
        let app = ready()
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["goal-will-wait"].waitForExistence(timeout: 5))
        app.textFields["goal-title"].click()
        app.textFields["goal-title"].typeText("Write hello")
        app.textViews["goal-prompt"].click()
        app.textViews["goal-prompt"].typeText("Create hello.txt.")
        app.buttons["Queue this goal"].click()
        let notice = app.staticTexts["notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue((notice.value as? String ?? "").contains("is queued"))
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Queued"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["goal-self-test"].exists, "the row offers the self-test")
        app.buttons["goal-self-test"].click()
        XCTAssertTrue(app.windows["main"].sheets.firstMatch.buttons["Run self-test"].waitForExistence(timeout: 5))
    }

    /// Trial finding 21: unless the owner wants to be asked, HQ starts the test itself and tells them when it fails.
    @MainActor
    func testANewVersionTestsItselfAndAFailureReachesTheInbox() throws {
        let app = launch(claude: Self.standIn, asks: false)
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.buttons["Not now"].click()
        XCTAssertTrue(app.descendants(matching: .any)["banner-HQ-CANARY-004"].waitForExistence(timeout: 60))
        app.typeKey("3", modifierFlags: .command)
        let notice = app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'failed the self-test'"))
        XCTAssertTrue(notice.firstMatch.waitForExistence(timeout: 5))
        app.buttons["dismiss-notice"].firstMatch.click()
        XCTAssertTrue(app.buttons["dismiss-notice"].waitForNonExistence(timeout: 5))
    }
}

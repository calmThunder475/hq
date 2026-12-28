import XCTest

/// The M4 trial re-run's findings 14, 16 and 17, in the app itself.
final class RestartTests: HQUITestCase {
    /// The demo runs on the fake adapter. HQ is force-quit while its approval waits; after a relaunch the card is
    /// still in the Inbox, and answering it lets the goal go on.
    @MainActor
    func testTheInboxCardSurvivesAForceQuitAndTheGoalGoesOn() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.buttons["run-demo"].click()
        app.typeKey("3", modifierFlags: .command)
        XCTAssertTrue(app.buttons["allow-once"].firstMatch.waitForExistence(timeout: 20))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.windows["main"].waitForExistence(timeout: 15))
        app.typeKey("3", modifierFlags: .command)
        let allow = app.buttons["allow-once"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "the card is still there")
        allow.click()
        let empty = app.staticTexts["No approvals waiting. Work is paused: HQ can't find Claude Code."]
        XCTAssertTrue(empty.waitForExistence(timeout: 15))
    }

    /// Discard asks first; Cancel keeps the goal, and Discard goal takes it off the board for good.
    @MainActor
    func testAGoalCanBeDiscardedFromTheTaskBoard() throws {
        let app = launch(claude: Self.standIn)
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.buttons["Not now"].click()
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.textFields["goal-title"].waitForExistence(timeout: 5))
        app.textFields["goal-title"].click()
        app.textFields["goal-title"].typeText("Write hello")
        app.textViews["goal-prompt"].click()
        app.textViews["goal-prompt"].typeText("Create hello.txt.")
        app.buttons["Queue this goal"].click()
        app.typeKey("2", modifierFlags: .command)
        let more = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'goal-more-'"))
            .firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.click()
        app.menuItems["discard-goal"].firstMatch.click()
        let dialog = app.windows["main"].sheets.firstMatch
        XCTAssertTrue(dialog.buttons["Discard goal"].waitForExistence(timeout: 5), "it asks first")
        dialog.buttons["Cancel"].click()
        XCTAssertTrue(app.staticTexts["Write hello"].waitForExistence(timeout: 5))
        more.click()
        app.menuItems["discard-goal"].firstMatch.click()
        XCTAssertTrue(dialog.buttons["Discard goal"].waitForExistence(timeout: 5))
        dialog.buttons["Discard goal"].click()
        let empty = app.staticTexts["No goals yet. Give the CEO one."]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        let notice = app.staticTexts["notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 3), "it says what happened")
        XCTAssertTrue(notice.waitForNonExistence(timeout: 12), "and goes by itself (trial finding 24)")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.windows["main"].waitForExistence(timeout: 15))
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(empty.waitForExistence(timeout: 10), "still gone after a relaunch")
    }
}

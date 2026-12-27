import XCTest

/// Launches HQ with temporary roots, its own preferences, no notifications, and no `claude` or a stand-in for one.
class HQUITestCase: XCTestCase {
    /// A signed-in version HQ has never seen, so work waits for the self-test. It never talks to a model.
    static let standIn = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "StandIn/claude").path

    @MainActor
    func launch(claude: String? = nil, asks: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        let id = UUID().uuidString
        let base = "/private/tmp/hq-ui-\(id.prefix(8))"
        app.launchEnvironment["HQ_DATA_ROOT"] = base + "/d"
        app.launchEnvironment["HQ_WORK_ROOT"] = base + "/w"
        app.launchEnvironment["HQ_CLAUDE"] = claude ?? base + "/no-claude"
        app.launchEnvironment["HQ_SELF_TEST_ASKS"] = asks ? "1" : "0"
        app.launchEnvironment["HQ_NO_NOTIFICATIONS"] = "1"
        app.launchEnvironment["HQ_BRAINS_ASKED"] = "1"
        app.launchEnvironment["HQ_DEFAULTS_SUITE"] = "local.hq.uitest.\(id)"
        app.launch()
        return app
    }
}

final class HQLaunchTests: HQUITestCase {
    @MainActor
    func testLaunchShowsEmptyOffice() throws {
        let app = launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let status = app.staticTexts["Work is paused: HQ can't find Claude Code"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), "the bar under the office says why nothing runs")
        let sidebar =
            app.outlines["sidebar"].exists || app.tables["sidebar"].exists
            || app.collectionViews["sidebar"].exists
        XCTAssertTrue(sidebar)
    }

    /// First launch: the readiness sheet names the missing CLI, the demo runs anyway, its held approval is
    /// answered from the Inbox, and the banner says real work waits.
    @MainActor
    func testFirstLaunchRunsTheDemoAndItsApprovalIsAnsweredFromTheInbox() throws {
        let app = launch()
        let demo = app.buttons["run-demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 15), "the readiness sheet offers the demo first")
        XCTAssertTrue(app.descendants(matching: .any)["check-claude"].exists)
        demo.click()
        XCTAssertTrue(app.descendants(matching: .any)["banner-HQ-CANARY-001"].waitForExistence(timeout: 10))
        let sidebar = app.outlines["sidebar"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5))
        sidebar.staticTexts["Inbox"].click()
        let allow = app.buttons["allow-once"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 20), "the demo holds on an approval")
        allow.click()
        XCTAssertTrue(
            app.staticTexts["No approvals waiting. Work is paused: HQ can't find Claude Code."].waitForExistence(
                timeout: 15))
    }

    /// M4's trial list: ⌘N opens New goal, which needs a title and a description; the goal list and Reports
    /// start empty. Nothing is started, so no CLI runs.
    @MainActor
    func testNewGoalSheetAndTheEmptyTrialLists() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("n", modifierFlags: .command)
        let title = app.textFields["goal-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let give = app.buttons["give-to-ceo"]
        XCTAssertFalse(give.isEnabled, "a goal needs a title and a description")
        title.click()
        title.typeText("Write hello")
        let prompt = app.textViews["goal-prompt"]
        prompt.click()
        prompt.typeText("Create hello.txt.")
        XCTAssertTrue(give.isEnabled)
        app.buttons["Cancel"].click()
        XCTAssertFalse(title.waitForExistence(timeout: 2))
        let sidebar = app.outlines["sidebar"]
        sidebar.staticTexts["Task board"].click()
        XCTAssertTrue(app.staticTexts["No goals yet. Press ⌘N to give the CEO one."].waitForExistence(timeout: 5))
        sidebar.staticTexts["Reports"].click()
        XCTAssertTrue(app.staticTexts["No Reports yet."].waitForExistence(timeout: 5))
    }

    /// Trial-run findings 6 and 7, with no CLI (so nothing runs and no quota is used): a started goal is on the
    /// Task board with the reason it isn't moving, the Office never says "quiet", and Usage lists the goal.
    @MainActor
    func testAStartedGoalShowsWhereItStandsOnEveryPage() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("n", modifierFlags: .command)
        let title = app.textFields["goal-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeText("Write hello")
        let prompt = app.textViews["goal-prompt"]
        prompt.click()
        prompt.typeText("Create hello.txt.")
        app.buttons["give-to-ceo"].click()
        let office = app.staticTexts["1 goal under way"]
        XCTAssertTrue(office.waitForExistence(timeout: 10), "the Office page counts the goal")
        let sidebar = app.outlines["sidebar"]
        sidebar.staticTexts["Task board"].click()
        let row = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'goal-write-hello'")
        ).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let waiting = app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Waiting: '")).firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 10), "the row says why the goal isn't moving")
        sidebar.staticTexts["Usage"].click()
        let usage = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'usage-write-hello'")
        ).firstMatch
        XCTAssertTrue(usage.waitForExistence(timeout: 10), "Usage lists the goal")
        XCTAssertFalse(app.descendants(matching: .any)["office-status"].exists)
    }
}

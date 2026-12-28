import XCTest

/// The 3D office in the real app: the demo's people show in it, a click opens their card, a parcel opens the Inbox.
final class OfficeTests: HQUITestCase {
    @MainActor
    private func openOffice(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["run-demo"].waitForExistence(timeout: 15))
        app.buttons["run-demo"].click()
        XCTAssertTrue(app.buttons["office-go-to"].waitForExistence(timeout: 20), "the models loaded")
    }

    @MainActor
    private func picture(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows["main"].screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testTheOfficeShowsTheDemoAndItsParcelOpensTheInbox() throws {
        let app = launch()
        openOffice(app)
        XCTAssertTrue(app.descendants(matching: .any)["zone-hub"].waitForExistence(timeout: 10))
        let parcel = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'parcel-'")
        ).firstMatch
        XCTAssertTrue(parcel.waitForExistence(timeout: 20), "the demo's held call is a parcel")
        picture(app, "Office with a parcel")
        parcel.click()
        XCTAssertTrue(app.buttons["allow-once"].firstMatch.waitForExistence(timeout: 5), "its card is in the Inbox")
    }

    @MainActor
    func testKeysMoveTheViewButNotWhileTyping() throws {
        let app = launch()
        openOffice(app)
        let badges = app.descendants(matching: .any)["office-badges"].firstMatch
        let walk = app.radioButtons["Walk"], overview = app.radioButtons["Overview"]
        XCTAssertTrue(overview.isSelected)
        app.descendants(matching: .any)["office"].firstMatch.click()
        app.typeKey("v", modifierFlags: [])
        XCTAssertTrue(walk.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["close-help"].waitForExistence(timeout: 5), "the controls show the first time")
        app.typeKey(.escape, modifierFlags: [])
        picture(app, "Walk-in view")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(overview.wait(for: \.isSelected, toEqual: true, timeout: 5), "Esc goes back to the overview")
        app.typeKey("b", modifierFlags: [])
        XCTAssertTrue(app.buttons["Show badges"].waitForExistence(timeout: 5))
        app.typeKey("n", modifierFlags: .command)
        let title = app.textFields["goal-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeText("vb")
        XCTAssertEqual(title.value as? String, "vb")
        app.buttons["Cancel"].click()
        XCTAssertEqual(badges.title, "Show badges", "typing b changed nothing")
        XCTAssertTrue(overview.isSelected, "typing v changed nothing")
    }

    @MainActor
    func testAPersonAndARobotHaveTheSameCardAndTheLookIsASetting() throws {
        let app = launch()
        openOffice(app)
        for (worker, name) in [("tech_lead", "Tech lead"), ("backend_developer", "Backend developer")] {
            let row = app.descendants(matching: .any)["worker-\(worker)"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.click()
            let title = app.staticTexts["employee-name"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertEqual(title.value as? String, name)
            XCTAssertTrue(app.descendants(matching: .any)["employee-look"].exists)
            picture(app, "Card of \(name)")
        }
        app.radioButtons["Person"].click()
        XCTAssertTrue(app.radioButtons["Person"].wait(for: \.isSelected, toEqual: true, timeout: 5))
        app.buttons["close-employee"].click()
        XCTAssertTrue(app.staticTexts["employee-name"].waitForNonExistence(timeout: 5))
    }

    /// Owner change 14: ⌘K finds a place by name, Return goes there, and M shows it on the map.
    @MainActor
    func testGoToAPlaceByName() throws {
        let app = launch()
        openOffice(app)
        app.typeKey("k", modifierFlags: .command)
        let search = app.textFields["go-to-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("library\r")
        XCTAssertTrue(search.waitForNonExistence(timeout: 5))
        app.typeKey("m", modifierFlags: [])
        XCTAssertTrue(app.descendants(matching: .any)["office-map"].waitForExistence(timeout: 5))
        picture(app, "The Library with the map")
    }

    /// Trial finding 26: W moves the camera, after everything that can lie over the office too. The panel of ⌥⌘M says where
    /// the camera is.
    @MainActor
    func testTheKeysMoveTheOwner() throws {
        let app = launch()
        openOffice(app)
        app.typeKey("m", modifierFlags: [.command, .option])
        let place = app.descendants(matching: .any)["state-Position"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 5))
        func walk(_ what: String) {
            sleep(2)  // the glide ends
            let before = place.label
            for _ in 0..<25 { app.typeKey("w", modifierFlags: []) }
            XCTAssertNotEqual(place.label, before, what)
        }
        for view in ["Walk", "Fly"] {
            app.radioButtons[view].click()
            if app.buttons["close-help"].waitForExistence(timeout: 2) { app.buttons["close-help"].click() }
            walk("\(view), from the start")
            sleep(12)  // long enough for the office to come to rest
            walk("\(view), after a rest")
            app.typeKey("k", modifierFlags: .command)
            app.textFields["go-to-search"].typeText("tech lead\r")
            walk("\(view), after Go to and with a card open")
            app.typeKey(",", modifierFlags: .command)
            sleep(1)
            app.typeKey("w", modifierFlags: .command)
            walk("\(view), after Settings")
        }
    }
}

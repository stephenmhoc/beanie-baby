import XCTest

@MainActor
final class BeanieUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-sample"] + arguments
        app.launch()
        return app
    }

    private func capture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testLoggingFeedsAndDiapers() {
        let app = launch()
        XCTAssert(app.buttons["Feed"].waitForExistence(timeout: 10))
        capture("1 today")

        // Two taps for a feed.
        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Save"].waitForExistence(timeout: 5))
        capture("2 feed")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Right, 15 min"].waitForExistence(timeout: 5))
        capture("3 saved")

        // Two taps for a diaper, then undo.
        app.buttons["Diaper"].tap()
        XCTAssert(app.buttons["Poop"].waitForExistence(timeout: 5))
        capture("4 diaper")
        app.buttons["Poop"].tap()
        XCTAssert(app.staticTexts["Saved Poop"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssert(app.staticTexts["Saved Poop"].waitForNonExistence(timeout: 5))

        // Fix the feed: it was hand fed.
        // It's the latest, so it's on top.
        let rights = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Right'"))
        let latest = rights.firstMatch
        XCTAssert(latest.isHittable)
        latest.tap()
        XCTAssert(app.staticTexts["Edit feed"].waitForExistence(timeout: 5))
        app.buttons["Left"].tap()
        capture("5 both")
        app.buttons["Hand fed"].tap()
        app.buttons["Formula"].tap()
        app.buttons["3 oz"].tap()
        capture("5 edit")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Changed to Formula, 3 oz"].waitForExistence(timeout: 5))

        app.buttons["Days"].tap()
        XCTAssert(app.staticTexts["Days"].waitForExistence(timeout: 5))
        capture("6 days")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Send an invite link"].waitForExistence(timeout: 5))
        capture("7 settings")
        app.buttons["Siri"].tap()
        XCTAssert(app.staticTexts["“Log pee in Beanie”"].waitForExistence(timeout: 5))
        capture("7 siri")
        app.navigationBars["Hey Siri…"].buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sync now'")).firstMatch.tap()
        XCTAssert(app.buttons["Sync now, Synced just now"].waitForExistence(timeout: 5))
        app.buttons["Feeding guide"].tap()
        XCTAssert(app.staticTexts["Pumped breast milk, each feed"].waitForExistence(timeout: 5))
        capture("16 guide")
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Cleveland Clinic'")).firstMatch.waitForExistence(timeout: 5))
        capture("17 guide end")
    }

    func testOpensAtTheLatestEntry() {
        let app = launch("-busy")
        // The latest feed in the sample is a left; the very latest entry is a pee.
        let pees = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pee'"))
        XCTAssert(pees.firstMatch.waitForExistence(timeout: 10))
        XCTAssert(pees.firstMatch.isHittable)
        capture("12 busy")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Formula'")).firstMatch.isHittable)
    }

    func testImportsANote() {
        let app = launch("-empty")
        XCTAssert(app.buttons["Dad"].waitForExistence(timeout: 10))
        app.buttons["Dad"].tap()
        app.buttons["Start logging"].tap()
        app.buttons["Settings"].tap()
        app.buttons["Import from Notes"].tap()
        let note = app.textViews["Note"]
        XCTAssert(note.waitForExistence(timeout: 5))
        note.tap()
        note.typeText("12/24\n5am: tried left\n12/25\n1:05am - 20 min on each side and 2ml hand feed\n3:40pm: pee\n5:00pm: home")
        capture("13 note")
        app.buttons["Read it"].tap()
        // The attempt is there, but not picked.
        XCTAssert(app.buttons["Import 3 entries"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["5:00pm: home"].exists)
        app.buttons["Breast milk"].tap()
        capture("14 check")
        app.buttons["Import 3 entries"].tap()
        XCTAssert(app.staticTexts["Imported 3 entries"].waitForExistence(timeout: 5))
        capture("15 imported")
    }

    func testFirstLaunch() {
        let app = launch("-empty")
        XCTAssert(app.buttons["Dad"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Start logging"].isEnabled)
        app.buttons["Dad"].tap()
        capture("0 welcome")
        app.buttons["Start logging"].tap()
        XCTAssert(app.staticTexts["Nothing yet today"].waitForExistence(timeout: 5))
        capture("8 empty")

        // The baby's name can come later.
        app.buttons["Settings"].tap()
        let name = app.textFields["Baby’s name"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Alexandria\n")
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(app.staticTexts["Alexandria today"].waitForExistence(timeout: 5))
        capture("9 named")

        // Millilitres instead of ounces.
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["ml"].waitForExistence(timeout: 5))
        app.buttons["ml"].tap()
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Hand fed"].waitForExistence(timeout: 5))
        app.buttons["Hand fed"].tap()
        app.buttons["10 ml"].tap()
        capture("10 ml")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Breast milk, 10 ml"].waitForExistence(timeout: 5))
        capture("11 first entry")
    }
}

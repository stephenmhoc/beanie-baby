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
        // It's the latest, so it's the last one, and on screen without scrolling.
        let rights = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Right'"))
        let latest = rights.element(boundBy: rights.count - 1)
        XCTAssert(latest.isHittable)
        latest.tap()
        XCTAssert(app.staticTexts["Edit feed"].waitForExistence(timeout: 5))
        app.buttons["Hand fed"].tap()
        app.buttons["3 oz"].tap()
        capture("5 edit")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Changed to Hand fed, 3 oz"].waitForExistence(timeout: 5))

        app.buttons["Days"].tap()
        XCTAssert(app.staticTexts["Days"].waitForExistence(timeout: 5))
        capture("6 days")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Send an invite link"].waitForExistence(timeout: 5))
        capture("7 settings")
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
        name.typeText("Olive\n")
        app.buttons["Done"].firstMatch.tap()
        XCTAssert(app.staticTexts["Olive today"].waitForExistence(timeout: 5))
        capture("9 named")

        // Millilitres instead of ounces.
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["ml"].waitForExistence(timeout: 5))
        app.buttons["ml"].tap()
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Hand fed"].waitForExistence(timeout: 5))
        app.buttons["Hand fed"].tap()
        app.buttons["90 ml"].tap()
        capture("10 ml")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Hand fed, 90 ml"].waitForExistence(timeout: 5))
        capture("11 first entry")
    }
}

import XCTest

@MainActor
final class BeanieUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String..., timeZone: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let timeZone { app.launchEnvironment["TZ"] = timeZone }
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

        // Pick what it was, then save.
        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Right"].waitForExistence(timeout: 5))
        sleep(1)
        capture("2 feed")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.buttons["Right"].tap()
        XCTAssert(app.buttons["Right"].isSelected)
        sleep(1)
        capture("2 picked")
        // Changing the other amount takes the pick back, as it doesn't say which milk.
        app.buttons["More, hand fed"].tap()
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.buttons["Right"].tap()
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Right, 15 min"].waitForExistence(timeout: 5))
        capture("3 saved")

        // A double tap only opens the sheet, whatever comes to lie under it.
        app.buttons["Feed"].doubleTap()
        XCTAssert(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssert(app.buttons["Close"].exists)
        // Nor does a tap that misses the buttons close it.
        app.staticTexts["Nursed"].tap()
        sleep(1)
        XCTAssert(app.buttons["Close"].exists)
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        // Closing doesn't save.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved'")).firstMatch.exists)

        // A diaper, then undo.
        app.buttons["Diaper"].tap()
        XCTAssert(app.buttons["Poop"].waitForExistence(timeout: 5))
        sleep(1)
        capture("4 diaper")
        app.buttons["Poop"].tap()
        // A stray tap above the sheet doesn't throw that away.
        app.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.12)).tap()
        sleep(1)
        XCTAssert(app.buttons["Poop"].isSelected)
        capture("4 picked")
        app.buttons["Save"].tap()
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
        app.buttons["Both"].firstMatch.tap()
        sleep(1)
        capture("5 both")
        app.buttons["Formula"].tap()
        XCTAssert(app.buttons["Formula"].isSelected)
        app.buttons["Hand fed"].tap()
        XCTAssert(app.buttons["3 oz"].waitForExistence(timeout: 5))
        capture("5 amounts")
        app.buttons["3 oz"].tap()
        capture("5 edit")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Changed to Formula, 3 oz"].waitForExistence(timeout: 5))

        app.buttons["Days"].tap()
        XCTAssert(app.staticTexts["Days"].waitForExistence(timeout: 5))
        capture("6 days")
        app.navigationBars.buttons.firstMatch.tap()

        // On a narrow iPhone it's folded away.
        if !app.buttons["Settings"].waitForExistence(timeout: 2) { app.navigationBars.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.93, dy: 0.5)).tap() }
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Send an invite link"].waitForExistence(timeout: 5))
        capture("7 settings")
        app.swipeUp()
        app.buttons["Siri"].tap()
        XCTAssert(app.staticTexts["“Log pee in Beanie”"].waitForExistence(timeout: 5))
        capture("7 siri")
        app.navigationBars["Hey Siri…"].buttons.firstMatch.tap()
        app.buttons["Muse"].tap()
        XCTAssert(app.buttons["Copy the message for Muse"].waitForExistence(timeout: 5))
        capture("29 muse")
        app.swipeUp()
        capture("30 muse more")
        app.navigationBars["Muse"].buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sync now'")).firstMatch.tap()
        XCTAssert(app.buttons["Sync now, Synced just now"].waitForExistence(timeout: 5))
        app.swipeDown()
        app.buttons["Feeding guide"].tap()
        XCTAssert(app.staticTexts["How much, each feed"].waitForExistence(timeout: 5))
        capture("16 guide")
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Cleveland Clinic'")).firstMatch.waitForExistence(timeout: 5))
        capture("17 guide end")
    }

    func testNotesAndTheDaysPage() {
        let app = launch()
        XCTAssert(app.buttons["Diaper"].waitForExistence(timeout: 10))
        app.buttons["Diaper"].tap()
        XCTAssert(app.buttons["Runny"].waitForExistence(timeout: 5))
        app.buttons["Runny"].tap()
        app.buttons["Brown"].tap()
        capture("20 diaper note")
        app.buttons["Poop"].tap()
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Poop"].waitForExistence(timeout: 5))
        // Not on the home screen.
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Runny'")).firstMatch.exists)

        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Feeding guide"].waitForExistence(timeout: 5))
        app.buttons["Feeding guide"].tap()
        XCTAssert(app.staticTexts["Now"].waitForExistence(timeout: 5))
        capture("21 guide from feed")
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Add a note"].tap()
        app.buttons["Bad latch"].tap()
        let words = app.descendants(matching: .any)["Note"].firstMatch
        XCTAssert(words.waitForExistence(timeout: 5))
        words.tap()
        words.typeText("better after a break\n")
        app.buttons["Right"].tap()
        sleep(1)
        capture("22 feed note")
        XCTAssert(app.buttons["Save"].isHittable)
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Right, 15 min"].waitForExistence(timeout: 5))

        app.buttons["Days"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today'")).firstMatch.tap()
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH 'old'")).firstMatch.waitForExistence(timeout: 5))
        let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bad latch, better after a break'")).firstMatch
        XCTAssert(saved.waitForExistence(timeout: 5))
        capture("23 today page")
        saved.tap()
        XCTAssert(app.buttons["Bad latch"].isSelected)
        sleep(1)
        capture("24 edit note")
        app.buttons["Close"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yesterday'")).firstMatch.tap()
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH 'old'")).firstMatch.waitForExistence(timeout: 5))
        capture("25 yesterday")
        app.swipeUp()
        capture("25 yesterday more")
        // A long title beside the age.
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label MATCHES '.*day, .*feeds.*' AND NOT label BEGINSWITH 'Today' AND NOT label BEGINSWITH 'Yesterday'")).element(boundBy: 1).tap()
        sleep(1)
        capture("28 weekday")
    }

    func testTheNightGoesOnAfterMidnight() {
        // Wherever it's just past midnight now. These names count westward.
        let hour = Calendar(identifier: .gregorian).dateComponents(in: .gmt, from: .now).hour!
        let app = launch(timeZone: hour <= 12 ? "Etc/GMT+\(hour)" : "Etc/GMT-\(24 - hour)")
        XCTAssert(app.staticTexts["Last night"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Nothing yet today"].exists)
        capture("26 after midnight")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Left'")).firstMatch.tap()
        XCTAssert(app.staticTexts["Edit feed"].waitForExistence(timeout: 5))
    }

    func testOpensAtTheLatestEntry() {
        let app = launch("-busy")
        // The latest feed in the sample is a left; the very latest entry is a pee.
        let pees = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pee'"))
        XCTAssert(pees.firstMatch.waitForExistence(timeout: 10))
        XCTAssert(pees.firstMatch.isHittable)
        capture("12 busy")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Formula'")).firstMatch.isHittable)
        // Halfway, so there's something under both bars.
        pees.firstMatch.press(forDuration: 0.05, thenDragTo: app.staticTexts["Beanie today"], withVelocity: .slow, thenHoldForDuration: 0.3)
        capture("27 scrolled")
    }

    func testImportsANote() {
        let app = launch("-empty")
        XCTAssert(app.buttons["Dad"].waitForExistence(timeout: 10))
        app.buttons["Dad"].tap()
        app.buttons["Start logging"].tap()
        app.buttons["Settings"].tap()
        XCTAssert(app.textFields["Baby’s name"].waitForExistence(timeout: 5))
        app.swipeUp()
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
        let born = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add a date' OR label == 'Born'")).firstMatch
        XCTAssert(born.waitForExistence(timeout: 5))
        born.tap()
        XCTAssert(app.datePickers.firstMatch.waitForExistence(timeout: 5))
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
        sleep(1)
        capture("10 feed ml")
        app.buttons["Hand fed"].tap()
        XCTAssert(app.buttons["10 ml"].waitForExistence(timeout: 5))
        // Born today, so these are the first day's.
        XCTAssert(app.buttons["1 ml"].exists)
        app.buttons["10 ml"].tap()
        capture("10 ml")
        app.buttons["Breast milk"].tap()
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Breast milk, 10 ml"].waitForExistence(timeout: 5))
        capture("11 first entry")
    }
}

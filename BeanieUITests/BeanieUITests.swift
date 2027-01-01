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

    /// Taps a row in Settings, once it has come out from behind the invite button.
    private func tapSetting(_ name: String, in app: XCUIApplication, above: Bool = false) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        let edge = app.buttons["Send an invite link"].frame.minY
        for _ in 0..<8 where !(row.exists && row.isHittable && row.frame.maxY < edge - 12) {
            if above { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
        row.tap()
    }

    /// Picks which questions show, from the menu at the top.
    private func filter(_ name: String, in app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Filter'")).firstMatch.tap()
        XCTAssert(app.buttons[name].waitForExistence(timeout: 5))
        sleep(1)
        capture("74 filter \(name)")
        app.buttons[name].tap()
        XCTAssert(app.buttons[name].waitForNonExistence(timeout: 5))
    }

    /// These go from page to page, and an iPad shows two of them at once.
    private func skipOnIPad() throws { try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad) }

    private func assertClear(_ field: XCUIElement, of button: XCUIElement) {
        XCTAssertLessThanOrEqual(field.frame.maxY, button.frame.minY, "\(field.frame) is under \(button.frame)")
    }

    func testLoggingFeedsAndDiapers() throws {
        try skipOnIPad()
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

        app.buttons["Details"].tap()
        // Called what the button to it says.
        XCTAssert(app.navigationBars["Details"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Days"].exists)
        capture("6 days")
        app.navigationBars.buttons.firstMatch.tap()

        // On a narrow iPhone it's folded away.
        if !app.buttons["Settings"].waitForExistence(timeout: 2) { app.navigationBars.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.93, dy: 0.5)).tap() }
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Send an invite link"].waitForExistence(timeout: 5))
        capture("7 settings")
        tapSetting("Siri", in: app)
        XCTAssert(app.staticTexts["“Log pee in Beanie”"].waitForExistence(timeout: 5))
        capture("7 siri")
        app.navigationBars["Hey Siri…"].buttons.firstMatch.tap()
        tapSetting("AI Agent Integrations", in: app)
        XCTAssert(app.navigationBars["AI Agent Integrations"].waitForExistence(timeout: 5))
        sleep(1)
        capture("29 agents")
        for _ in 0..<4 where !app.buttons["New shortcut"].isHittable { app.swipeUp() }
        XCTAssert(app.buttons["New shortcut"].isHittable)
        capture("30 agents more")
        app.navigationBars["AI Agent Integrations"].buttons.firstMatch.tap()
        tapSetting("Sync now", in: app)
        XCTAssert(app.buttons["Sync now, Synced just now"].waitForExistence(timeout: 5))
        tapSetting("Feeding guide", in: app, above: true)
        XCTAssert(app.staticTexts["How much, each feed"].waitForExistence(timeout: 5))
        capture("16 guide")
        let source = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Cleveland Clinic'")).firstMatch
        for _ in 0..<6 where !(source.exists && source.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssert(source.exists)
        capture("17 guide end")
    }

    func testNotesAndTheDaysPage() throws {
        try skipOnIPad()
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
        words.typeText("better after a break")
        sleep(1)
        capture("21 typing")
        assertClear(words, of: app.buttons["Save"])
        words.typeText("\n")
        app.buttons["Right"].tap()
        sleep(1)
        capture("22 feed note")
        XCTAssert(app.buttons["Save"].isHittable)
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Right, 15 min"].waitForExistence(timeout: 5))

        app.buttons["Details"].tap()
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

    func testQuestionsForThePediatrician() throws {
        try skipOnIPad()
        let app = launch()
        XCTAssert(app.buttons["Details"].waitForExistence(timeout: 10))
        app.buttons["Details"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For the pediatrician'")).firstMatch
        XCTAssert(card.waitForExistence(timeout: 5))
        capture("60 days card")
        card.tap()
        XCTAssert(app.staticTexts["3 to ask"].waitForExistence(timeout: 5))
        sleep(1)
        capture("61 questions")

        // The microphone listens at once, and the words stay when changing over to the keyboard.
        app.buttons["Talk to add a question"].tap()
        XCTAssert(app.staticTexts["Listening"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["Should we wake her at night to eat?"].waitForExistence(timeout: 5))
        capture("62 listening")
        app.buttons["Type"].tap()
        let words = app.descendants(matching: .any)["Question"].firstMatch
        XCTAssert(words.waitForExistence(timeout: 5))
        XCTAssertEqual(words.value as? String, "Should we wake her at night to eat?")
        XCTAssert(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("63 said then typing")
        assertClear(words, of: app.buttons["Save"])
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Question saved"].waitForExistence(timeout: 5))
        XCTAssert(app.staticTexts["4 to ask"].exists)

        // Saved straight from listening.
        app.buttons["Talk to add a question"].tap()
        XCTAssert(app.staticTexts["Should we wake her at night to eat?"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["5 to ask"].waitForExistence(timeout: 5))
        app.buttons["Undo"].tap()
        XCTAssert(app.staticTexts["4 to ask"].waitForExistence(timeout: 5))

        // The bar opens the keyboard. A new one shows, whichever list was open.
        filter("Resolved", in: app)
        XCTAssert(app.buttons["Filter: Resolved"].exists)
        app.buttons["Type a question"].tap()
        XCTAssert(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        words.typeText("When is her next shot?")
        sleep(1)
        capture("64 typing")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["5 to ask"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'When is her next shot?'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Filter: Unresolved"].exists)
    }

    func testWeight() throws {
        try skipOnIPad()
        let app = launch()
        XCTAssert(app.buttons["Details"].waitForExistence(timeout: 10))
        app.buttons["Details"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch
        XCTAssert(card.waitForExistence(timeout: 5))
        XCTAssert(card.label.contains("7 lb"))
        capture("80 weight card")
        card.tap()
        XCTAssert(app.buttons["Add weight"].waitForExistence(timeout: 5))
        sleep(1)
        // So far from the birth weight, now and at each weighing.
        XCTAssert(app.staticTexts["−2 oz (−1.8%) from birth weight"].exists)
        XCTAssert(app.staticTexts["−7% from birth"].exists)
        capture("81 weight")

        // The wheels start at the last one.
        app.buttons["Add weight"].tap()
        let ounces = app.pickerWheels.element(boundBy: 1)
        XCTAssert(ounces.waitForExistence(timeout: 5))
        XCTAssertEqual(app.pickerWheels.element(boundBy: 0).value as? String, "7 lb")
        XCTAssertEqual(ounces.value as? String, "0 oz")
        XCTAssert(app.staticTexts["Same as yesterday"].exists)
        ounces.adjust(toPickerWheelValue: "3 oz")
        XCTAssert(app.staticTexts["+3 oz since yesterday"].waitForExistence(timeout: 5))
        sleep(1)
        capture("82 weight wheels")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved 7 lb 3 oz"].waitForExistence(timeout: 5))
        sleep(1)
        capture("83 weight saved")
        app.buttons["Undo"].tap()
        XCTAssert(app.staticTexts["Saved 7 lb 3 oz"].waitForNonExistence(timeout: 5))

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yesterday'")).firstMatch.tap()
        XCTAssert(app.staticTexts["Edit weight"].waitForExistence(timeout: 5))
        sleep(1)
        capture("84 edit weight")
        app.buttons["Delete"].tap()
        XCTAssert(app.staticTexts["Deleted 7 lb"].waitForExistence(timeout: 5))

        // Without a birth weight, it asks for one, on the day itself.
        XCTAssertFalse(app.buttons["Add birth weight"].exists)
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Birth weight'")).firstMatch.tap()
        XCTAssert(app.staticTexts["Edit weight"].waitForExistence(timeout: 5))
        app.buttons["Delete"].tap()
        XCTAssert(app.buttons["Add birth weight"].waitForExistence(timeout: 5))
        // Until it goes, the message about the delete can be over it.
        XCTAssert(app.buttons["Undo"].waitForNonExistence(timeout: 15))
        app.buttons["Add birth weight"].tap()
        XCTAssert(app.staticTexts["Birth weight"].waitForExistence(timeout: 5))
        sleep(1)
        capture("87 birth weight")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "2 oz")
        app.buttons["Save"].tap()
        XCTAssert(app.buttons["Add birth weight"].waitForNonExistence(timeout: 5))
    }

    func testFirstWeight() throws {
        try skipOnIPad()
        let app = launch("-empty")
        XCTAssert(app.buttons["Dad"].waitForExistence(timeout: 10))
        app.buttons["Dad"].tap()
        app.buttons["Start logging"].tap()
        app.buttons["Details"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch.tap()
        XCTAssert(app.staticTexts["No weights yet"].waitForExistence(timeout: 5))
        sleep(1)
        capture("85 no weights")
        app.buttons["Add weight"].tap()
        // Nothing to go by yet, so it isn't a weight until someone says so.
        XCTAssert(app.staticTexts["Turn the wheels to set it"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.pickerWheels.element(boundBy: 1).adjust(toPickerWheelValue: "6 oz")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved 7 lb 6 oz"].waitForExistence(timeout: 5))
        sleep(1)
        capture("86 first weight")
    }

    func testResolvingQuestions() throws {
        try skipOnIPad()
        let app = launch()
        XCTAssert(app.buttons["Details"].waitForExistence(timeout: 10))
        app.buttons["Details"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For the pediatrician'")).firstMatch.tap()
        // One tap, and nothing to fill in.
        XCTAssert(app.buttons["Resolve How long can she sleep before we wake her to eat?"].waitForExistence(timeout: 5))
        app.buttons["Resolve How long can she sleep before we wake her to eat?"].tap()
        XCTAssert(app.staticTexts["2 to ask"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save"].exists)
        app.buttons["Undo"].tap()
        XCTAssert(app.staticTexts["3 to ask"].waitForExistence(timeout: 5))
        app.buttons["Resolve Is all this sneezing okay?"].tap()
        XCTAssert(app.staticTexts["2 to ask"].waitForExistence(timeout: 5))
        sleep(1)
        capture("65 resolved")
        // Off the list, and in the other one.
        let done = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Is all this sneezing'")).firstMatch
        XCTAssertFalse(done.exists)
        filter("Resolved", in: app)
        XCTAssert(done.waitForExistence(timeout: 5))
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Do we need vitamin D'")).firstMatch.waitForNonExistence(timeout: 5))
        sleep(1)
        capture("65 only resolved")

        // A note later. Clear of the buttons at the bottom, and of what just got saved above them.
        let bar = app.buttons["Type a question"].frame.minY - 70
        func reach(_ card: XCUIElement) {
            for _ in 0..<4 where !(card.exists && card.frame.maxY < bar) { app.swipeUp(velocity: .slow) }
        }
        reach(done)
        done.tap()
        // Said, and then away from it: what was said is still there after coming back.
        XCTAssert(app.buttons["Say the note"].waitForExistence(timeout: 5))
        app.buttons["Say the note"].tap()
        XCTAssert(app.staticTexts["Should we wake her at night to eat?"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For the pediatrician'")).firstMatch.tap()
        XCTAssert(app.staticTexts["2 to ask"].waitForExistence(timeout: 5))
        // It opens on what's still to ask.
        XCTAssert(app.buttons["Filter: Unresolved"].exists)
        XCTAssertFalse(done.exists)
        filter("Resolved", in: app)
        XCTAssert(done.waitForExistence(timeout: 5))
        // Halfway through saying more, the other list has its buttons, and the note keeps.
        reach(done)
        done.tap()
        XCTAssert(app.buttons["Say the note"].waitForExistence(timeout: 5))
        app.buttons["Say the note"].tap()
        let twice = "Should we wake her at night to eat? Should we wake her at night to eat?"
        XCTAssert(app.staticTexts[twice].waitForExistence(timeout: 5))
        filter("Unresolved", in: app)
        XCTAssert(app.buttons["Type a question"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Cancel"].waitForNonExistence(timeout: 5))
        filter("Resolved", in: app)
        XCTAssert(done.waitForExistence(timeout: 5))
        reach(done)
        done.tap()
        let note = app.descendants(matching: .any)["What did they say?"].firstMatch
        XCTAssert(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, twice)
        // Cancel forgets it.
        app.buttons["Cancel"].tap()
        XCTAssert(app.buttons["Cancel"].waitForNonExistence(timeout: 5))
        reach(done)
        done.tap()
        XCTAssert(note.waitForExistence(timeout: 5))
        sleep(1)
        capture("66 note")
        note.tap()
        note.typeText("Yes, it clears her nose")
        sleep(1)
        capture("67 typing a note")
        XCTAssert(app.buttons["Save"].isHittable)
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Note saved"].waitForExistence(timeout: 5))
        sleep(1)
        capture("68 noted")

        // Another tap on its circle, and it's back on the list with its note.
        let again = app.buttons["Ask again: Is all this sneezing okay?"]
        XCTAssert(again.waitForExistence(timeout: 5))
        reach(again)
        again.tap()
        XCTAssert(app.staticTexts["Back on the list"].waitForExistence(timeout: 5))
        XCTAssert(again.waitForNonExistence(timeout: 5))
        filter("Unresolved", in: app)
        // With very large text, the top has scrolled away.
        for _ in 0..<4 where !app.staticTexts["3 to ask"].exists { app.swipeDown(velocity: .slow) }
        XCTAssert(app.staticTexts["3 to ask"].exists)
        XCTAssert(app.buttons.matching(NSPredicate(format: "label CONTAINS 'clears her nose'")).firstMatch.exists)

        // Changing one, then deleting it.
        let vitamins = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Do we need vitamin D'")).firstMatch
        for _ in 0..<4 where !(vitamins.exists && vitamins.isHittable) { app.swipeDown(velocity: .slow) }
        // On its first line. With very large text, its middle is behind the buttons.
        vitamins.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssert(app.staticTexts["Edit question"].waitForExistence(timeout: 5))
        sleep(1)
        capture("69 editing")
        app.buttons["Delete"].tap()
        XCTAssert(app.staticTexts["Question deleted"].waitForExistence(timeout: 5))
    }

    func testTalkingNeedsTheMicrophone() throws {
        try skipOnIPad()
        let app = launch("-nomic", "-empty")
        XCTAssert(app.buttons["Dad"].waitForExistence(timeout: 10))
        app.buttons["Dad"].tap()
        app.buttons["Start logging"].tap()
        app.buttons["Details"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For the pediatrician'")).firstMatch.tap()
        XCTAssert(app.staticTexts["No questions yet"].waitForExistence(timeout: 5))
        capture("70 no questions")
        // There's always the keyboard.
        app.buttons["Talk to add a question"].tap()
        XCTAssert(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        XCTAssert(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("71 no microphone")
        app.descendants(matching: .any)["Question"].firstMatch.typeText("Can she have a bath?")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["1 to ask"].waitForExistence(timeout: 5))
        // Either list can be empty, and the other is still a tap away.
        filter("Resolved", in: app)
        XCTAssert(app.staticTexts["Nothing resolved yet"].waitForExistence(timeout: 5))
        sleep(1)
        capture("72 none resolved")
        filter("Unresolved", in: app)
        app.buttons["Resolve Can she have a bath?"].tap()
        XCTAssert(app.staticTexts["Nothing left to ask"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["All resolved"].exists)
        XCTAssert(app.buttons["Filter: Unresolved"].isHittable)
        sleep(1)
        capture("73 all resolved")
    }

    func testTheSimpleLook() throws {
        try skipOnIPad()
        let app = launch()
        if !app.buttons["Settings"].waitForExistence(timeout: 5) { app.navigationBars.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.93, dy: 0.5)).tap() }
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Send an invite link"].waitForExistence(timeout: 5))
        tapSetting("Simple", in: app)
        XCTAssert(app.buttons["Simple"].isSelected)
        capture("40 setting")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Right"].waitForExistence(timeout: 5))
        sleep(1)
        capture("41 simple feed")
        // Nursing says when it started. A bottle is now.
        XCTAssert(app.staticTexts["Started"].exists)
        app.buttons["Formula"].tap()
        XCTAssert(app.staticTexts["Now"].waitForExistence(timeout: 5))
        capture("41 simple bottle")
        app.buttons["Right"].tap()
        XCTAssert(app.staticTexts["Started"].waitForExistence(timeout: 5))
        sleep(1)
        capture("42 simple picked")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Right, 15 min"].waitForExistence(timeout: 5))

        app.buttons["Diaper"].tap()
        XCTAssert(app.buttons["Poop"].waitForExistence(timeout: 5))
        sleep(1)
        capture("43 simple diaper")
        // Pulled down by its title, it goes away without saving.
        app.staticTexts["Diaper"].firstMatch.press(forDuration: 0.05, thenDragTo: app.buttons["Save"])
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Saved Poop"].exists)

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Right'")).firstMatch.tap()
        XCTAssert(app.staticTexts["Edit feed"].waitForExistence(timeout: 5))
        app.buttons["Add a note"].tap()
        sleep(1)
        capture("44 simple edit")
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        app.buttons["Details"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For the pediatrician'")).firstMatch.tap()
        XCTAssert(app.buttons["Type a question"].waitForExistence(timeout: 5))
        sleep(1)
        capture("46 simple questions")
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Resolve '"))
        for left in [2, 1] {
            open.firstMatch.tap()
            XCTAssert(app.staticTexts["\(left) to ask"].waitForExistence(timeout: 5))
        }
        open.firstMatch.tap()
        XCTAssert(app.staticTexts["Nothing left to ask"].waitForExistence(timeout: 5))
        sleep(1)
        capture("46 simple none left")
        app.buttons["Type a question"].tap()
        XCTAssert(app.staticTexts["New question"].waitForExistence(timeout: 5))
        sleep(1)
        capture("47 simple question")
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weight'")).firstMatch.tap()
        app.buttons["Add weight"].tap()
        XCTAssert(app.pickerWheels.firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("48 simple weight")
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yesterday'")).firstMatch.tap()
        sleep(1)
        capture("45 simple day")
    }

    /// Only on an iPad: today and the days side by side, whichever way it's held.
    func testQuestionsOnAnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launch()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'For the pediatrician'")).firstMatch
        XCTAssert(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssert(app.staticTexts["3 to ask"].waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Feed"].isHittable)
        sleep(1)
        capture("58 landscape questions")
        app.buttons["Talk to add a question"].tap()
        XCTAssert(app.staticTexts["Should we wake her at night to eat?"].waitForExistence(timeout: 5))
        // Turning it keeps what was said.
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssert(app.staticTexts["Should we wake her at night to eat?"].exists)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        app.buttons["Type"].tap()
        XCTAssert(app.descendants(matching: .any)["Question"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        capture("59 landscape question")
        XCTAssert(app.buttons["Save"].isHittable)
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["4 to ask"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Question saved").count, 1)
        app.buttons["Resolve Is all this sneezing okay?"].tap()
        XCTAssert(app.staticTexts["3 to ask"].waitForExistence(timeout: 5))
        filter("Resolved", in: app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Is all this sneezing'")).firstMatch.tap()
        XCTAssert(app.buttons["Save"].waitForExistence(timeout: 5))
        sleep(1)
        capture("59 landscape resolving")
        app.buttons["Save"].tap()
        XCTAssert(app.buttons["Save"].waitForNonExistence(timeout: 5))
    }

    func testOnAnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        XCTAssert(app.buttons["Feed"].waitForExistence(timeout: 10))
        sleep(1)
        capture("50 portrait")
        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Right"].waitForExistence(timeout: 5))
        sleep(1)
        capture("51 portrait feed")
        // Turning it keeps what was picked.
        app.buttons["Right"].tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssert(app.buttons["Right"].isSelected)
        capture("52 landscape feed")
        app.buttons["Save"].tap()
        XCTAssert(app.staticTexts["Saved Right, 15 min"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Saved Right, 15 min").count, 1)
        capture("53 landscape")
        // Beside today, not over it.
        XCTAssertFalse(app.buttons["Details"].exists)
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Right'")).firstMatch
        today.swipeUp()
        today.swipeUp()
        // Its row on the left. The one on the right has dots between the counts, which aren't in its label.
        app.buttons.matching(NSPredicate(format: "label MATCHES 'Yesterday, [0-9]+ feeds?, [0-9]+ diapers?'")).firstMatch.tap()
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH 'old'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssert(app.buttons["Feed"].isHittable)
        sleep(1)
        capture("54 landscape day")
        // An edit from the column on the right outlives it, and so does the day.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Formula'")).firstMatch.tap()
        XCTAssert(app.staticTexts["Edit feed"].waitForExistence(timeout: 5))
        app.buttons["Breast milk"].tap()
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssert(app.staticTexts["Edit feed"].exists)
        XCTAssert(app.buttons["Breast milk"].isSelected)
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        let day = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH 'old'")).firstMatch
        XCTAssert(day.exists)
        capture("54 portrait day")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        XCTAssert(day.exists)
        XCTAssert(app.staticTexts["Beanie today"].isHittable)
        app.buttons["Diaper"].tap()
        XCTAssert(app.buttons["Poop"].waitForExistence(timeout: 5))
        sleep(1)
        capture("55 landscape diaper")
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        // Lying down with the keyboard up is the least room there is.
        app.buttons["Feed"].tap()
        XCTAssert(app.buttons["Add a note"].waitForExistence(timeout: 5))
        app.buttons["Add a note"].tap()
        let words = app.descendants(matching: .any)["Note"].firstMatch
        XCTAssert(words.waitForExistence(timeout: 5))
        words.tap()
        words.typeText("sleepy")
        sleep(1)
        capture("56 landscape note")
        XCTAssert(app.buttons["Save"].isHittable)
        assertClear(words, of: app.buttons["Save"])
        // Nor does it end up under Save when the keyboard grows while it's being written in.
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        capture("56 landscape note again")
        assertClear(words, of: app.buttons["Save"])
        app.buttons["Close"].tap()
        XCTAssert(app.buttons["Close"].waitForNonExistence(timeout: 5))
        app.buttons["Settings"].tap()
        XCTAssert(app.buttons["Send an invite link"].waitForExistence(timeout: 5))
        sleep(1)
        capture("57 settings")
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

    func testExports() throws {
        try skipOnIPad()
        let app = launch()
        XCTAssert(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        XCTAssert(app.textFields["Baby’s name"].waitForExistence(timeout: 5))
        tapSetting("Export all data", in: app)
        // The share sheet, with the file's name on it.
        XCTAssert(app.otherElements["ActivityListView"].waitForExistence(timeout: 10))
        sleep(1)
        capture("80 export")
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

import XCTest

/// Drives the real app. Screenshots are kept for review by eye.
@MainActor
final class JigsawUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
    }

    private func launch(_ extra: [String] = [], language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(\(language))", "-AppleLocale", language,
                               "-pieceCount", "12", "-rotates", "NO", "-sounds", "NO"] + extra
        app.launch()
        return app
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openDaily(_ app: XCUIApplication, size: Int? = nil) {
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 20))
        XCTAssertLessThan(app.buttons["daily"].frame.height, 270, "the banner must not cover what comes below")
        app.buttons["daily"].tap()
        let start = app.buttons["start"]
        XCTAssert(start.waitForExistence(timeout: 10))
        if let size { app.buttons["size-\(size)"].tap() }
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: start)
        waitForExpectations(timeout: 15)
        keep("setup")
        start.tap()
        XCTAssert(app.staticTexts["piece-count"].waitForExistence(timeout: 60))
    }

    private func count(_ app: XCUIApplication) -> Int {
        Int(app.staticTexts["piece-count"].label.filter(\.isNumber)) ?? -1
    }

    /// The first piece in the tray strip.
    private func firstPiece(_ app: XCUIApplication) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 60, dy: -76))
    }

    func testDragAndResume() {
        let app = launch()
        openDaily(app)
        let total = count(app)
        XCTAssertEqual(total, 12)
        sleep(1)
        keep("board")

        firstPiece(app).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)))
        XCTAssertEqual(count(app), total - 1)
        firstPiece(app).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7)))
        XCTAssertEqual(count(app), total - 2)
        keep("dragged")

        app.buttons["close-board"].tap()
        let resume = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'continue-'")).firstMatch
        XCTAssert(resume.waitForExistence(timeout: 10))
        keep("library")
        resume.tap()
        XCTAssert(app.staticTexts["piece-count"].waitForExistence(timeout: 60))
        XCTAssertEqual(count(app), total - 2)
    }

    func testFinishShowsUpInGallery() {
        let app = launch(["-nearly-done", "-celebration", "confetti"])
        openDaily(app)
        for left in [2, 1, 0] {
            app.buttons["hint"].tap()
            let place = app.buttons["Place a Piece for Me"]
            XCTAssert(place.waitForExistence(timeout: 10))
            // The clock ticks while the menu is open; the menu must keep working.
            usleep(2_500_000)
            place.tap()
            if left > 0 {
                let tray = app.staticTexts["piece-count"]
                expectation(for: NSPredicate { _, _ in self.count(app) == left }, evaluatedWith: tray)
                waitForExpectations(timeout: 10)
            }
        }
        keep("celebration")
        XCTAssert(app.buttons["done"].waitForExistence(timeout: 20))
        sleep(1)
        keep("finished")
        app.buttons["done"].tap()
        openTab(app, "Finished")
        XCTAssert(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'finished-'")).firstMatch.waitForExistence(timeout: 10))
        keep("gallery")
    }

    func testEveryCelebration() {
        for show in ["balloons", "fireworks", "stars"] {
            let app = launch(["-nearly-done", "-celebration", show])
            openDaily(app)
            for left in [2, 1, 0] {
                app.buttons["hint"].tap()
                let place = app.buttons["Place a Piece for Me"]
                XCTAssert(place.waitForExistence(timeout: 10))
                place.tap()
                if left > 0 {
                    expectation(for: NSPredicate { _, _ in self.count(app) == left }, evaluatedWith: app.staticTexts["piece-count"])
                    waitForExpectations(timeout: 10)
                }
            }
            // First the finished puzzle and the show alone, then the message.
            sleep(2)
            keep("show-\(show)")
            XCTAssert(app.buttons["done"].waitForExistence(timeout: 20))
            sleep(1)
            keep("message-\(show)")
            app.buttons["done"].tap()
            app.terminate()
        }
    }

    func testLargePuzzleOpens() {
        let app = launch(["-pieceCount", "500"])
        openDaily(app, size: 500)
        XCTAssertGreaterThan(count(app), 440)
        app.switches["edges"].tap()
        sleep(1)
        keep("500-edges")
    }

    func testFrench() {
        let app = launch(language: "fr")
        XCTAssert(app.staticTexts["Puzzle du jour"].firstMatch.waitForExistence(timeout: 20)
            || app.buttons["daily"].label.contains("Puzzle du jour"))
        keep("french")
    }

    func testUnknownLanguageFallsBackToEnglish() {
        let app = launch(language: "de")
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 20))
        XCTAssert(app.buttons["daily"].label.contains("Puzzle of the Day"))
    }

    func testPortraitAndOtherScreens() {
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        XCTAssert(app.buttons["daily"].waitForExistence(timeout: 20))
        keep("portrait-library")
        for name in ["My Photos", "Settings"] {
            openTab(app, name)
            sleep(1)
            keep("portrait-\(name)")
        }
        openTab(app, "Puzzles")
        openDaily(app)
        sleep(1)
        keep("portrait-board")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        keep("rotated-board")
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        // A tab is a cell in the sidebar (landscape) and a button in the bar (portrait).
        let bar = app.buttons[name].firstMatch
        let sidebar = app.cells.matching(NSPredicate(format: "label == %@", name)).firstMatch
        let deadline = Date.now.addingTimeInterval(15)
        while !bar.exists, !sidebar.exists, Date.now < deadline { usleep(300_000) }
        let tab = sidebar.exists ? sidebar : bar
        XCTAssert(tab.exists)
        tab.tap()
    }
}

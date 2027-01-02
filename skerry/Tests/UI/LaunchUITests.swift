import XCTest

/// Runs the demo and keeps a picture of every main screen. CI exports them.
@MainActor
final class LaunchUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SkerryDemo"] + arguments
        app.launch()
        return app
    }

    /// Finds any element by identifier. Screens are "screen.<name>".
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func picture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func settle() { Thread.sleep(forTimeInterval: 1.5) }

    func testTabs() {
        let app = launch()
        XCTAssertTrue(element("screen.home", in: app).waitForExistence(timeout: 30))
        settle()
        for tab in ["Home", "Explore", "Library", "Settings"] {
            // An iPad shows the tab bar at the top, where each tab is also a button.
            let button = app.buttons[tab].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), tab)
            button.tap()
            XCTAssertTrue(element("screen.\(tab.lowercased())", in: app).waitForExistence(timeout: 10), tab)
            settle()
            picture("tab-\(tab.lowercased())")
        }
    }

    func testNativePlayer() {
        let app = launch("-SkerryScreen", "player")
        XCTAssertTrue(element("screen.player", in: app).waitForExistence(timeout: 30))
        let time = app.staticTexts["player.time"]
        XCTAssertTrue(time.waitForExistence(timeout: 10))
        // The clip really plays when the clock leaves zero.
        let moved = NSPredicate { _, _ in !time.label.hasPrefix("0:00 ") }
        wait(for: [XCTNSPredicateExpectation(predicate: moved, object: nil)], timeout: 30)
        picture("player-native")
        element("player.minimize", in: app).tap()
        XCTAssertTrue(element("miniPlayer", in: app).waitForExistence(timeout: 10))
        settle()
        picture("player-mini")
        element("miniPlayer.close", in: app).tap()
        XCTAssertTrue(element("miniPlayer", in: app).waitForNonExistence(timeout: 10))
    }

    func testYouTubePlayer() {
        let app = launch("-SkerryScreen", "youTube")
        XCTAssertTrue(element("screen.youTubePlayer", in: app).waitForExistence(timeout: 30))
        settle()
        settle()
        picture("player-youtube")
        element("player.minimize", in: app).tap()
        XCTAssertTrue(app.staticTexts["Tap to continue"].exists || element("miniPlayer", in: app).waitForExistence(timeout: 10))
        settle()
        picture("player-youtube-mini")
    }

    func testLayoutsAndDark() {
        for (layout, appearance) in [("list", "dark"), ("grid", "light"), ("cards", "black")] {
            let app = launch("-SkerryLayout", layout, "-SkerryAppearance", appearance)
            XCTAssertTrue(element("screen.home", in: app).waitForExistence(timeout: 30))
            settle()
            settle()
            picture("home-\(layout)-\(appearance)")
            app.terminate()
        }
    }

    func testSheets() {
        for (screen, name) in [("report", "Report"), ("youTubeTerms", "youTubeTerms"), ("onboarding", "onboarding"), ("channel", "channel")] {
            let app = launch("-SkerryScreen", screen)
            let found = screen == "report" ? app.navigationBars[name] : element("screen.\(name)", in: app)
            XCTAssertTrue(found.waitForExistence(timeout: 30), screen)
            settle()
            picture("screen-\(screen)")
            app.terminate()
        }
    }
}

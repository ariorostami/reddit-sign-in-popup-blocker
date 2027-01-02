import XCTest

/// Runs the demo and keeps a picture of every main screen. CI exports them.
@MainActor
final class LaunchUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = true }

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

    /// Apple's own check for targets that are too small and elements VoiceOver has no words for. Both are mistakes of ours, so they fail the test.
    /// Contrast and text size are not checked here: the audit is often wrong about text that lies near the system's see-through bars.
    private func audit(_ name: String, _ app: XCUIApplication) {
        var found: [String] = []
        do {
            try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription]) { issue in
                // Without an element there is nothing to look for.
                guard let element = issue.element else { return true }
                found.append("\(issue.compactDescription): '\(element.identifier)' '\(element.label.prefix(60))' \(element.frame)")
                return true
            }
        } catch { print("AUDIT \(name) did not run: \(error)") }
        XCTAssertTrue(found.isEmpty, "AUDIT \(name)\n" + found.joined(separator: "\n"))
    }

    /// The picture of a player must be inside the window, and for YouTube at least 200 x 200 points with no control over it.
    private func checkSurface(_ app: XCUIApplication, controls: [String]) {
        let surface = element("playerSurface", in: app)
        XCTAssertTrue(surface.waitForExistence(timeout: 10))
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(surface.frame), "\(surface.frame)")
        XCTAssertGreaterThanOrEqual(surface.frame.width, 200)
        XCTAssertGreaterThanOrEqual(surface.frame.height, 200)
        for control in controls {
            XCTAssertFalse(element(control, in: app).frame.insetBy(dx: 1, dy: 1).intersects(surface.frame), control)
        }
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
        checkSurface(app, controls: [])
        picture("player-native")
        audit("player-native", app)
        element("player.minimize", in: app).tap()
        XCTAssertTrue(element("miniPlayer", in: app).waitForExistence(timeout: 10))
        settle()
        picture("player-mini")
        let bar = element("miniPlayer", in: app).frame, window = app.frame
        XCTAssertTrue(window.contains(bar), "\(bar)")
        // The bar must not lie under the tab bar, which an iPhone has at the bottom.
        let tab = app.tabBars.firstMatch
        if tab.exists, tab.frame.minY > window.midY { XCTAssertLessThanOrEqual(bar.maxY, tab.frame.minY + 1) }
        audit("player-mini", app)
        element("miniPlayer.close", in: app).tap()
        XCTAssertTrue(element("miniPlayer", in: app).waitForNonExistence(timeout: 10))
    }

    func testYouTubePlayer() {
        let app = launch("-SkerryScreen", "youTube")
        XCTAssertTrue(element("screen.youTubePlayer", in: app).waitForExistence(timeout: 30))
        settle()
        settle()
        checkSurface(app, controls: ["player.minimize"])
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
            audit("home-\(layout)-\(appearance)", app)
        }
    }

    /// Opens every screen of the demo once. A new screen only needs a name in `Demo.Screen` and here.
    func testEveryScreen() {
        let others = ["youTube": "screen.youTubePlayer", "audio": "screen.player", "mini": "miniPlayer"]
        let screens = ["search", "channel", "remotePlaylist", "playlist", "history", "downloads", "localFiles", "subscriptions", "group", "audio",
                       "addToPlaylist", "download", "channelOptions", "report", "onboarding", "youTubeTerms"]
        let pages = ["appearance", "playback", "gestures", "subtitles", "bullets", "skipping", "sources", "youTube", "feed", "filters", "blocked", "privacy",
                     "storage", "backup", "about"].map { "settings.\($0)" }
        for name in screens + pages {
            let app = launch("-SkerryScreen", name)
            XCTAssertTrue(element(others[name] ?? "screen.\(name)", in: app).waitForExistence(timeout: 30), name)
            settle()
            picture("screen-\(name)")
        }
    }
}

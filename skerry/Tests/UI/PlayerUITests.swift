import XCTest

/// Finding something, playing it, and the controls of both players.
final class PlayerUITests: DemoTestCase {
    func testSearchAndPlay() {
        launch()
        expect("screen.home", timeout: 30)
        openTab("Explore")
        tap("explore.search")
        let field = expect(app.searchFields.firstMatch)
        field.tap()
        field.typeText("tide tables")
        picture("search-typing")
        tap("search.submit")
        let result = button(containing: "Tide tables as a distributed system")
        expect(result)
        picture("search-results")
        result.tap()
        expect("screen.player")
        expect("the title below the picture") { self.element("panel.title").label == "Tide tables as a distributed system" }
        expect("the clip plays") { self.clock > 0 }
        checkSurface()
    }

    func testMiniPlayer() {
        launch("-SkerryScreen", "player")
        expect("screen.player", timeout: 30)
        expect("the clip plays", timeout: 30) { self.clock > 0 }
        checkSurface()
        picture("player-native", isMoving: true)
        audit("player-native")
        tap("player.minimize")
        let bar = expect("miniPlayer")
        picture("player-mini", isMoving: true)
        XCTAssertTrue(app.frame.contains(bar.frame), "\(bar.frame)")
        // The bar must not lie under the tab bar, which an iPhone has at the bottom.
        let tabs = app.tabBars.firstMatch
        if tabs.exists, tabs.frame.minY > app.frame.midY { XCTAssertLessThanOrEqual(bar.frame.maxY, tabs.frame.minY + 1) }
        audit("player-mini")
        bar.tap()
        expect("screen.player")
        tap("player.minimize")
        tap("miniPlayer.close")
        expectGone(element("miniPlayer"))
    }

    /// Pause, then move with a button, a double tap and the scrubber, and look at the clock each time.
    func testControls() {
        launch("-SkerryScreen", "player")
        expect("screen.player", timeout: 30)
        expect("the clip plays", timeout: 30) { self.clock > 0 }
        pause()
        let start = clock
        tap("player.forward")
        expect("forward by 10 seconds") { abs(self.clock - start - 10) <= 1 }

        let surface = element("playerSurface")
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.15)).doubleTap()
        expect("a double tap on the right goes forward") { abs(self.clock - start - 20) <= 1 }
        picture("player-double-tap", isMoving: true)
        surface.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.15)).doubleTap()
        expect("a double tap on the left goes back") { abs(self.clock - start - 10) <= 1 }

        let line = element("player.scrubber")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        expect("the scrubber goes to the middle") { abs(self.clock - 20) <= 2 }
    }

    func testFullScreenAndLock() {
        launch("-SkerryScreen", "player")
        expect("screen.player", timeout: 30)
        expect("the clip plays", timeout: 30) { self.clock > 0 }
        // Paused, the controls stay.
        pause()
        tap("player.fullscreen")
        expect("player.lock")
        picture("player-fullscreen")
        audit("player-fullscreen")
        tap("player.lock")
        expect("player.unlock")
        XCTAssertFalse(element("player.playPause").exists, "A locked player shows no controls")
        picture("player-locked")
        // The button hides after a while. A tap anywhere brings it back.
        if !element("player.unlock").exists { element("playerSurface").tap() }
        tap("player.unlock")
        tap("player.fullscreen")
        expect("panel.title")
        XCTAssertFalse(element("player.lock").exists)
    }

    func testPlayerSheets() {
        launch("-SkerryScreen", "player")
        expect("screen.player", timeout: 30)
        pause()
        tap("player.speed")
        expect("screen.player.speed")
        app.buttons["1.5 times"].tap()
        picture("player-speed")
        tap("player.sheetDone")
        expect("the speed is shown") { self.element("player.speed").label == "Speed, 1.5 times" }

        tap("player.quality")
        expect("screen.player.streams")
        picture("player-quality")
        button(containing: "480p").tap()
        expect("the quality changes") { self.element("player.quality").label == "Quality, 480p" }

        app.buttons["Subtitles"].tap()
        expect("screen.player.captions")
        button(containing: "English").tap()
        expect(label(containing: "Timing"))
        picture("player-subtitles")
        tap("player.sheetDone")

        app.buttons["Comments on the video"].tap()
        expect("screen.player.comments")
        picture("player-timed-comments")
        tap("player.sheetDone")

        app.buttons["Sleep timer"].tap()
        expect("screen.player.sleep")
        picture("player-sleep")
        button(containing: "At the end of this video").tap()
        expect("the timer is on") { self.app.buttons["Sleep timer"].isSelected }
    }

    func testPanel() {
        launch("-SkerryScreen", "player")
        expect("screen.player", timeout: 30)
        pause()
        for tab in ["Chapters", "Segments", "Comments", "Related", "Queue"] {
            let chip = element("panel.tabs").buttons[tab]
            expect(chip, tab)
            chip.tap()
            expect("\(tab) is chosen") { chip.isSelected }
            picture("panel-\(tab.lowercased())")
        }
        // Scrolled out of sight by now on an iPhone.
        element("panel.tabs").swipeRight()
        let about = element("panel.tabs").buttons["About"]
        about.tap()
        expect("About is chosen") { about.isSelected }
    }

    func testYouTubePlayer() {
        launch("-SkerryScreen", "youTube")
        expect("screen.youTubePlayer", timeout: 30)
        expect("the page reports the time", timeout: 30) { self.clock > 0 }
        checkSurface(controls: ["player.minimize", "player.playPause", "player.speed"])
        picture("player-youtube", isMoving: true)
        audit("player-youtube")
        tap("player.minimize")
        expect(app.buttons.matching(NSPredicate(format: "identifier == 'miniPlayer' AND label CONTAINS 'Tap to continue'")).firstMatch, "the bar says that YouTube waits")
        picture("player-youtube-mini")
    }

    /// Controls hide while a video plays, and can do so between two steps of a test. So this taps the middle of the picture until it is paused:
    /// that presses the button when it is there, and brings it back when it is not.
    private func pause() {
        let play = element("player.playPause"), middle = expect("playerSurface").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // A snapshot, unlike `label`, may fail without failing the test.
        func isPaused() -> Bool { (try? play.snapshot())?.label == "Play" }
        for _ in 0..<8 where !isPaused() {
            middle.tap()
            if wait(upTo: 1.5, until: isPaused) { return }
        }
        XCTAssertTrue(isPaused(), "It can't be paused")
    }
}

import XCTest

/// Opens every screen of the demo and keeps a picture of it.
final class LaunchUITests: DemoTestCase {
    override func setUp() async throws { continueAfterFailure = true }

    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    func testTabs() {
        launch()
        expect("screen.home", timeout: 30)
        for tab in ["Home", "Explore", "Library", "Settings"] {
            openTab(tab)
            picture("tab-\(tab.lowercased())")
            audit("tab-\(tab.lowercased())")
        }
    }

    func testLayoutsAndDark() {
        for (layout, appearance) in [("list", "dark"), ("grid", "light"), ("cards", "black")] {
            launch("-SkerryLayout", layout, "-SkerryAppearance", appearance)
            expect("screen.home", timeout: 30)
            expect(button(containing: "Forty seconds of sea"))
            picture("home-\(layout)-\(appearance)")
            audit("home-\(layout)-\(appearance)")
        }
    }

    func testDarkScreens() {
        for (screen, appearance) in [("channel", "dark"), ("library", "dark"), ("player", "dark"), ("settings", "black"), ("youTubeTerms", "black")] {
            launch("-SkerryScreen", screen, "-SkerryAppearance", appearance)
            expect("screen.\(screen)", timeout: 30)
            picture("\(screen)-\(appearance)", isMoving: screen == "player")
        }
    }

    /// What someone sees who has added nothing yet.
    func testEmptyLibrary() {
        launch("-SkerryEmpty")
        expect("screen.home", timeout: 30)
        picture("empty-home")
        openTab("Library")
        picture("empty-library")
        for screen in ["history", "downloads", "localFiles", "subscriptions"] {
            launch("-SkerryEmpty", "-SkerryScreen", screen)
            expect("screen.\(screen)", timeout: 30)
            picture("empty-\(screen)")
        }
    }

    /// The largest text size. Everything has to stay reachable, so the audit runs here too.
    func testLargestText() {
        let size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for screen in ["home", "channel", "player", "youTube", "settings.filters"] {
            launch(["-SkerryScreen", screen] + size)
            expect(screen == "youTube" ? "screen.youTubePlayer" : "screen.\(screen)", timeout: 30)
            picture("large-\(screen)", isMoving: screen == "player")
            audit("large-\(screen)")
        }
    }

    /// A phone on its side has little height, and an iPad shows the panel beside the picture.
    func testLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        for screen in ["home", "channel", "settings.appearance", "player", "audio", "youTube"] {
            launch("-SkerryScreen", screen)
            expect(["youTube": "screen.youTubePlayer", "audio": "screen.player"][screen] ?? "screen.\(screen)", timeout: 30)
            if ["player", "youTube"].contains(screen) { checkSurface() }
            // A paused player keeps its controls in view.
            if screen == "player" { pause() }
            picture("landscape-\(screen)", isMoving: screen == "audio")
            audit("landscape-\(screen)")
        }
    }

    /// A new screen only needs a name in `Demo.Screen` and here.
    func testScreens() {
        open(["search", "channel", "remotePlaylist", "playlist", "history", "downloads", "localFiles", "subscriptions", "group", "audio",
              "addToPlaylist", "download", "channelOptions", "report", "importFile", "onboarding", "youTubeTerms"])
    }

    func testSettingsPages() {
        open(["appearance", "playback", "gestures", "subtitles", "bullets", "skipping", "sources", "youTube", "feed", "filters", "blocked", "privacy",
              "storage", "backup", "about"].map { "settings.\($0)" })
    }

    private func open(_ screens: [String]) {
        let others = ["audio": "screen.player", "importFile": "screen.import"]
        for name in screens {
            launch("-SkerryScreen", name)
            expect(others[name] ?? "screen.\(name)", timeout: 30)
            if name == "audio" { expect("the episode plays", timeout: 30) { self.clock > 0 } }
            picture("screen-\(name)", isMoving: name == "audio")
            audit("screen-\(name)")
        }
    }
}

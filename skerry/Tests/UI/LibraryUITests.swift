import XCTest

/// Playlists, blocking, filters, import, the theme and YouTube's terms, each from the first tap to the result.
final class LibraryUITests: DemoTestCase {
    private let feature = "Forty seconds of sea"

    func testMakePlaylistAndAdd() {
        launch("-SkerryScreen", "player")
        expect("screen.player", timeout: 30)
        tap("panel.addToPlaylist")
        let field = expect("addToPlaylist.name")
        field.tap()
        field.typeText("Rainy days")
        picture("playlist-new-name")
        tap("addToPlaylist.create")
        expect(app.staticTexts["Added to “Rainy days”"])
        tap("player.minimize")
        openTab("Library")
        let playlist = button(containing: "Rainy days")
        scroll(to: playlist, in: "screen.library").tap()
        expect("screen.playlist")
        expect(button(containing: feature))
        picture("playlist-new")
    }

    /// Blocking hides everything from a channel at once, and "Undo" brings it back.
    func testBlockAndUndo() {
        launch()
        let item = button(containing: feature)
        expect(item, timeout: 30)
        item.press(forDuration: 1)
        let block = app.buttons["Block Harbour Light Films"]
        expect(block)
        picture("item-menu")
        block.tap()
        expectGone(item)
        XCTAssertFalse(button(containing: "Harbour Light Films").exists, "Something from the blocked channel is still listed")
        picture("blocked", isMoving: true)
        expect(app.buttons["Undo"]).tap()
        expect(item)
    }

    func testFilter() {
        launch("-SkerryScreen", "settings.filters")
        expect("screen.settings.filters", timeout: 30)
        tap("filters.add")
        let pattern = expect("filterEditor.pattern")
        pattern.tap()
        pattern.typeText("steaming")
        let sample = expect("filterEditor.sample")
        sample.tap()
        sample.typeText("Steaming a plank")
        expect("the example is hidden, but it says '\(element("filterEditor.result").label)'") { self.element("filterEditor.result").label == "Hidden" }
        picture("filter-editor")
        tap("filterEditor.save")
        expectGone(element("screen.filterEditor"))
        expect(button(containing: "steaming"))
        picture("filters")
        openTab("Home")
        expect(button(containing: feature))
        XCTAssertFalse(button(containing: "Steaming oak for a boat").exists, "The filter hides nothing")
    }

    func testImport() {
        launch("-SkerryScreen", "importFile")
        expect("screen.import", timeout: 30)
        for text in ["From another app", "Subscriptions", "SoundCloud channels are not supported"] { expect(label(containing: text)) }
        scroll(to: element("import.start"), in: "screen.import").tap()
        expect("import.done")
        picture("import-done")
        tap("import.done")
        // A tab behind a closing sheet takes no touch.
        expectGone(element("screen.import"))
        openTab("Library")
        tap("library.subscriptions")
        expect("screen.subscriptions")
        scroll(to: label(containing: "Net Menders"), in: "screen.subscriptions")
        picture("subscriptions-imported")
    }

    func testBackupAndRestore() {
        launch("-SkerryScreen", "settings.backup")
        expect("screen.settings.backup", timeout: 30)
        scroll(to: element("backup.now"), in: "screen.settings.backup").tap()
        // The last row of the page, so the new backup above it is in view too.
        scroll(to: app.buttons["Reset all settings"], in: "screen.settings.backup")
        expectGone(element("toast"))
        // A touch on the spot: iOS 18 says that no menu inside a list row can be hit, and opens it all the same.
        expect("backup.options").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        expect(app.buttons["Restore…"]).tap()
        expect("screen.import")
        picture("restore-contents")
        scroll(to: element("import.mode.replace"), in: "screen.import").tap()
        expect("replacing is chosen") { self.element("import.mode.replace").isSelected }
        scroll(to: element("import.start"), in: "screen.import").tap()
        // Replacing asks first.
        expect(app.buttons["Replace library"]).tap()
        tap("import.done")
        // A tab behind a closing sheet takes no touch.
        expectGone(element("screen.import"))
        openTab("Library")
        expect(button(containing: "For the long crossing"))
    }

    func testTheme() {
        launch("-SkerryScreen", "settings.appearance", "-SkerryAppearance", "light")
        for theme in ["dark", "black", "light"] {
            let tile = expect("appearance.\(theme)", timeout: 30)
            tile.tap()
            expect("\(theme) is chosen") { tile.isSelected }
            picture("theme-\(theme)")
        }
    }

    /// YouTube opens only after its terms, which also say what blocking ads means and let the user switch it off.
    func testYouTubeTerms() {
        launch("-SkerryScreen", "youTubeTerms")
        expect("screen.youTubeTerms", timeout: 30)
        XCTAssertFalse(element("screen.youTubePlayer").exists, "YouTube opened before its terms were agreed to")
        let statement = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Blocking them breaks YouTube's Terms of Service")).firstMatch
        expect(statement, "what blocking ads means")
        let blocks = scroll(to: element("youTubeTerms.blockAds"), in: "screen.youTubeTerms")
        XCTAssertEqual(blocks.value as? String, "1")
        // The switch is at the end of its row.
        blocks.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        expect("ads are no longer blocked") { blocks.value as? String == "0" }
        picture("terms-ads-allowed")
        tap("youTubeTerms.accept")
        expect("screen.youTubePlayer")
    }

    func testOnboarding() {
        launch("-SkerryScreen", "onboarding")
        expect("screen.onboarding", timeout: 30)
        for page in 1...6 {
            picture("onboarding-\(page)")
            if element("onboarding.done").exists { break }
            tap("onboarding.continue")
        }
        tap("onboarding.done")
        expect("screen.home")
    }
}

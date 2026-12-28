import XCTest

/// Turns the extension on in Settings the way a person would. check.sh then tests it in Safari.
final class ExtensionTests: XCTestCase {
    let extensionName = "Reddit Sign-In Popup Blocker"
    let output = "/tmp/safari-shots"
    let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(output)/\(name).png"))
    }

    func fail(_ message: String, _ app: XCUIApplication) {
        shot("failure")
        print("TREE", app.debugDescription)
        XCTFail(message)
    }

    func tap(_ label: String, in app: XCUIApplication) {
        let element = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ AND elementType IN %@", label,
            [XCUIElement.ElementType.button.rawValue, XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.staticText.rawValue])).firstMatch
        sleep(2) // A tap during the push animation is lost.
        for _ in 0..<12 {
            if element.waitForExistence(timeout: 2), element.isHittable { element.tap(); return }
            app.swipeUp()
        }
        fail("Could not find \(label)", app)
    }

    func testTurnOnExtension() {
        let app = XCUIApplication(bundleIdentifier: "com.ariorostami.redditpopupblocker")
        app.launch()
        sleep(3)
        shot("app")

        settings.launch()
        tap("Apps", in: settings)
        tap("Safari", in: settings)
        tap("Extensions", in: settings)
        shot("extensions")
        tap(extensionName, in: settings)
        let toggle = settings.switches["Allow Extension"]
        if !toggle.waitForExistence(timeout: 5) { tap(extensionName, in: settings) }
        if !toggle.waitForExistence(timeout: 5) { fail("No Allow Extension switch", settings) }
        print("STATE before:", toggle.value ?? "nil", "| site:", settings.cells["reddit.com"].exists ? settings.cells["reddit.com"].label : "none")
        let control = toggle.switches.firstMatch.exists ? toggle.switches.firstMatch : toggle
        if toggle.value as? String == "1" { control.tap(); sleep(2) } // Already on: switch it off and on again.
        control.tap()
        sleep(2)
        shot("extension-on")
        tap("reddit.com", in: settings)
        tap("Allow", in: settings)
        sleep(1)
        // iPhone pushes a separate screen for the choice; go back to the summary.
        let back = settings.buttons.matching(identifier: "BackButton").firstMatch
        if !toggle.exists, back.exists { back.tap(); sleep(2) }
        shot("extension-allowed")
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let site = settings.cells["reddit.com"]
        print("STATE allow extension:", toggle.value ?? "nil", "| site:", site.label)
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(site.label, "reddit.com, Allow")
    }
}

import XCTest

/// Turns the extension on in Settings the way a person would, then checks it in Safari.
final class ExtensionTests: XCTestCase {
    let appName = "Popup Blocker for Reddit"
    let extensionName = "Reddit Sign-In Popup Blocker"
    let output = "/tmp/safari-shots"
    let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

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
        for _ in 0..<12 {
            if element.waitForExistence(timeout: 2), element.isHittable { element.tap(); return }
            app.swipeUp()
        }
        fail("Could not find \(label)", app)
    }

    func check(_ name: String, _ expected: String) {
        safari.open(URL(string: "https://www.reddit.com/\(name)?\(UUID().uuidString)")!)
        // First-run tips can cover the page, so read the whole tree instead of querying for the element.
        let deadline = Date().addingTimeInterval(40)
        while !safari.debugDescription.contains("label: '\(name) popup \(expected)'") {
            if Date() > deadline { fail("\(name): expected popup \(expected)", safari); return }
            sleep(1)
        }
        let close = safari.otherElements["TipView"].buttons["Close"]
        if close.exists { close.tap() }
        shot("\(name)-\(expected.replacingOccurrences(of: " ", with: "-"))")
    }

    func testExtension() {
        check("mobile", "present scroll locked")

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
        if !toggle.waitForExistence(timeout: 5) { fail("No Allow Extension switch", settings) }
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        sleep(2)
        shot("extension-on")
        print("TREE", settings.debugDescription)
        tap("www.reddit.com", in: settings)
        tap("Allow", in: settings)
        shot("extension-allowed")

        check("mobile", "removed scroll free")
        check("desktop", "removed scroll free")
        check("unrelated", "present scroll locked")
    }
}

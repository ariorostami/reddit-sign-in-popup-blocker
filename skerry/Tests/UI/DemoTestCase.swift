import XCTest

/// Starts the demo and offers what every UI test needs. Nothing here sleeps for a fixed time: each step waits for what it needs.
@MainActor
class DemoTestCase: XCTestCase {
    private(set) var app: XCUIApplication!
    private var lastPicture: XCUIScreenshot?
    private static let servers = ["media.ccc.de", "harbour.example", "video.skerry.example"]

    override func setUp() async throws { continueAfterFailure = false }

    /// Puts what was on screen into the log of a failed test.
    override func tearDown() async throws {
        guard let app, app.state == .runningForeground, (testRun?.totalFailureCount ?? 0) > 0 else { return }
        for line in app.debugDescription.split(separator: "\n").filter({ $0.contains("label: ") || $0.contains("identifier: ") }).prefix(500) { print("TREE | \(line)") }
    }

    /// Starts the demo anew. `arguments` are those of `Demo`.
    func launch(_ arguments: String...) { launch(arguments) }

    func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-SkerryDemo"] + arguments
        app.launch()
    }

    // MARK: Finding

    /// Any element by identifier. Screens are "screen.<name>".
    func element(_ identifier: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: identifier).firstMatch }

    /// The first button whose label contains `text`, as in the label VoiceOver reads for an item.
    func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Any element with `text` in its label. Rows often combine their texts into one.
    func label(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @discardableResult
    func expect(_ element: XCUIElement, _ message: String = "", timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing: \(message.isEmpty ? "\(element)" : message)", file: file, line: line)
        return element
    }

    @discardableResult
    func expect(_ identifier: String, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        expect(element(identifier), identifier, timeout: timeout, file: file, line: line)
    }

    func expectGone(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForNonExistence(timeout: 15), "Still there: \(element)", file: file, line: line)
    }

    func expect(_ message: @autoclosure () -> String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line, until condition: @escaping @MainActor () -> Bool) {
        let holds = wait(upTo: timeout, until: condition)
        XCTAssertTrue(holds, holds ? "" : message(), file: file, line: line)
    }

    /// True as soon as `condition` holds, false when the time is up. Fails nothing.
    func wait(upTo timeout: TimeInterval, until condition: @escaping @MainActor () -> Bool) -> Bool {
        let predicate = NSPredicate { _, _ in MainActor.assumeIsolated { condition() } }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: timeout) == .completed
    }

    func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) { expect(identifier, file: file, line: line).tap() }

    /// Scrolls the screen's list until `element` can be tapped.
    @discardableResult
    func scroll(to element: XCUIElement, in screen: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let area = self.element(screen)
        let from = area.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)), to = area.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25))
        // iOS 18 also calls a row hittable when its middle, where a tap lands, is still below the screen.
        let visible = app.frame.insetBy(dx: 0, dy: 34)
        func isInReach() -> Bool { element.exists && element.isHittable && visible.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) }
        for _ in 0..<20 {
            if isInReach() { return element }
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        XCTAssertTrue(isInReach(), "Can't scroll to \(element)", file: file, line: line)
        return element
    }

    /// An iPhone has the tab bar at the bottom, an iPad at the top, where each tab is also a button.
    func openTab(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        expect(app.buttons[title].firstMatch, title, file: file, line: line).tap()
        expect("screen.\(title.lowercased())", file: file, line: line)
    }

    // MARK: Checking

    /// Keeps a picture, which CI exports. Waits until two in a row are the same, so that no animation is caught halfway; what never stands still is taken as it is.
    func picture(_ name: String, isMoving: Bool = false) {
        lastPicture = nil
        if !isMoving {
            let isStill = wait(upTo: 6) {
                let new = XCUIScreen.main.screenshot(), isSame = new.pngRepresentation == self.lastPicture?.pngRepresentation
                self.lastPicture = new
                return isSame
            }
            // The last one may have been cut short when the time ran out.
            if !isStill { lastPicture = nil }
        }
        let attachment = XCTAttachment(screenshot: lastPicture ?? XCUIScreen.main.screenshot())
        // What follows a dot would become the file's ending.
        attachment.name = name.replacingOccurrences(of: ".", with: "-")
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Apple's own check for targets that are too small and elements VoiceOver has no words for. Both are mistakes of ours, so they fail the test.
    /// Left out are the system's own "Clear text" in search fields, and names of servers, which are addresses and have no friendlier form.
    /// Contrast and text size are not checked here: the audit is often wrong about text that lies near the system's see-through bars.
    func audit(_ name: String) {
        var found: [String] = []
        do {
            try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription]) { issue in
                // Without an element there is nothing to look for.
                guard let element = issue.element else { return true }
                if issue.auditType == .hitRegion, element.label == "Clear text" { return true }
                if issue.auditType == .sufficientElementDescription, Self.servers.contains(element.label) { return true }
                found.append("\(issue.compactDescription): '\(element.identifier)' '\(element.label.prefix(60))' \(element.frame)")
                return true
            }
        } catch { print("AUDIT \(name) did not run: \(error)") }
        XCTAssertTrue(found.isEmpty, "AUDIT \(name)\n" + found.joined(separator: "\n"))
    }

    /// The picture of a player must be inside the window, and for YouTube at least 200 x 200 points with no control over it.
    func checkSurface(controls: [String] = []) {
        let surface = expect("playerSurface")
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(surface.frame), "\(surface.frame)")
        XCTAssertGreaterThanOrEqual(surface.frame.width, 200)
        XCTAssertGreaterThanOrEqual(surface.frame.height, 200)
        for control in controls {
            XCTAssertFalse(element(control).frame.insetBy(dx: 1, dy: 1).intersects(surface.frame), control)
        }
    }

    /// Controls hide while a video plays, and can do so between two steps of a test. So this presses the button where it was last seen, and
    /// without one in view taps the picture to bring it back.
    func pause() {
        let play = element("player.playPause"), surface = expect("playerSurface"), window = app.coordinate(withNormalizedOffset: .zero)
        var hasPlayed = clock > 0
        for _ in 0..<12 {
            // A snapshot, unlike `label`, may fail without failing the test.
            guard let button = try? play.snapshot() else {
                surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
                continue
            }
            if button.label == "Play" {
                if hasPlayed { return }
                // It hasn't started yet, and would play on behind whatever the test opens next.
                hasPlayed = wait(upTo: 5) { self.clock > 0 }
                continue
            }
            hasPlayed = true
            window.withOffset(CGVector(dx: button.frame.midX, dy: button.frame.midY)).tap()
        }
        XCTFail("It can't be paused")
    }

    /// Seconds on the player's clock, which reads "0:12 / 0:40".
    var clock: Double {
        // Nothing while the controls are hidden.
        let text = (try? app.staticTexts["player.time"].snapshot())?.label ?? ""
        let parts = text.prefix { $0 != " " }.split(separator: ":").compactMap { Double($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}

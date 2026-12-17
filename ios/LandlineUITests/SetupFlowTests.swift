import XCTest

/// First run as a person does it, and the links a scanned code opens. Runs in
/// the "Landline Accessibility" scheme, with the other tests that launch the app.
final class SetupFlowTests: XCTestCase {
    private let link = URL(string: "landline://add?host=other.tail1a2b3.ts.net")!

    override func setUp() { continueAfterFailure = false }

    private func launch(_ environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["LANDLINE_DEMO_ACCESS": "available", "LANDLINE_DEMO_TAILSCALE": "1",
                                 "LANDLINE_DEMO_FRESH": "1"]
            .merging(environment) { $1 }
        app.launch()
        return app
    }

    private func appears(_ element: XCUIElement) -> Bool { element.waitForExistence(timeout: 5) }

    func testTheGuideWalksForwardAndBack() {
        let app = launch()
        app.buttons["SET UP MY COMPUTER"].tap()
        XCTAssertTrue(appears(app.staticTexts["STEP 1 OF 4"]))
        app.buttons["NEXT"].tap()
        app.buttons["DONE, IT'S ON"].tap()
        XCTAssertTrue(appears(app.staticTexts["STEP 3 OF 4"]))
        app.buttons["I'LL DO IT"].tap()
        XCTAssertTrue(appears(app.buttons["COPY THE LINE"]))
        app.buttons["MY AI AGENT"].tap()
        app.buttons["COPY THE PROMPT"].tap()
        XCTAssertTrue(appears(app.buttons["copied"]))
        app.buttons["IT FINISHED"].tap()
        XCTAssertTrue(appears(app.buttons["SCAN THE CODE"]))

        // iOS may end the app while the user is at the computer.
        app.terminate()
        app.launchEnvironment["LANDLINE_DEMO_FRESH"] = nil
        app.launch()
        XCTAssertTrue(appears(app.staticTexts["STEP 4 OF 4"]))

        app.buttons["SCAN THE CODE"].tap()
        XCTAssertTrue(appears(app.staticTexts["There is no camera here. Type the address instead."]))
        app.buttons.matching(NSPredicate(format: "label ==[c] %@", "close")).firstMatch.tap()
        app.buttons["PREVIOUS STEP"].tap()
        XCTAssertTrue(appears(app.staticTexts["STEP 3 OF 4"]))
    }

    func testACodeOnFirstRunFillsInTheLastStep() {
        let app = launch()
        app.open(link)
        XCTAssertTrue(appears(app.alerts["Add this computer?"]))
        app.alerts.buttons["Add and connect"].tap()
        XCTAssertTrue(appears(app.staticTexts["STEP 4 OF 4"]))
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "other.tail1a2b3.ts.net")
    }

    func testACodeIsAskedAboutOverAListAndOverATerminal() {
        for screen in ["list", "terminal"] {
            let app = launch(["LANDLINE_DEMO": screen])
            app.open(link)
            XCTAssertTrue(appears(app.alerts["Add this computer?"]), screen)
            app.alerts.buttons["Cancel"].tap()
            app.open(link)
            XCTAssertTrue(appears(app.alerts["Add this computer?"]), screen)
            app.alerts.buttons["Add and connect"].tap()
            XCTAssertTrue(appears(app.staticTexts["other"]), screen)
            app.terminate()
        }
    }

    func testALinkToAnythingElseIsIgnored() {
        let app = launch()
        app.open(URL(string: "landline://add?host=evil.example.com")!)
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2))
    }

    /// The same gate as `AccessibilityAuditTests`, over each step of the guide.
    func testEveryStepPassesTheAudit() throws {
        var findings: [String] = []
        for step in 0...4 {
            let app = launch(["LANDLINE_DEMO_SETUP_STEP": "\(step)"])
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
            sleep(3)
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .elementDetection]) {
                findings.append("[step \(step)] \($0.compactDescription) :: \($0.element?.label ?? "-")")
                return true
            }
            app.terminate()
        }
        XCTAssertEqual(findings, [])
    }
}

final class NoticeFlowTests: XCTestCase {
    /// Turning notices on asks iOS, and the answer sticks.
    func testTurningNoticesOnAsksPermission() {
        let app = XCUIApplication()
        app.launchEnvironment = ["LANDLINE_DEMO": "settings", "LANDLINE_DEMO_ACCESS": "unlocked"]
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launch()
        let toggle = app.buttons["NOTIFY WHEN A COMPUTER NEEDS YOU"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(NSPredicate(format: "value == %@", "on").evaluate(with: toggle) ||
                      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "on"),
                                                                     object: toggle)], timeout: 5) == .completed)
    }
}

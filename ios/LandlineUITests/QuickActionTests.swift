import XCTest

/// The app icon's long-press menu, from SpringBoard, cold and warm.
final class QuickActionTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func pick(_ title: String) {
        XCUIDevice.shared.press(.home)
        // The icon may sit on another page of the home screen.
        let icon = springboard.icons["Landline"]
        XCTAssertTrue(icon.waitForExistence(timeout: 5))
        for _ in 0..<4 where !icon.isHittable { springboard.swipeLeft() }
        icon.press(forDuration: 1.2)
        let item = springboard.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title + ",")).firstMatch
        if !item.waitForExistence(timeout: 5) { print("SPRINGBOARD-DUMP\n" + springboard.debugDescription) }
        XCTAssertTrue(item.exists, "no \(title) in the icon menu")
        item.tap()
    }

    func testAMachineOpensFromTheIcon() {
        let app = XCUIApplication()
        app.launchEnvironment = ["LANDLINE_DEMO": "list", "LANDLINE_DEMO_ACCESS": "unlocked"]
        app.launch()
        XCTAssertTrue(app.staticTexts["macbook"].waitForExistence(timeout: 5))
        // Warm: the app is still running behind SpringBoard.
        pick("studio")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(app.staticTexts["GEOM"].waitForExistence(timeout: 8), "the terminal did not open")
        // Cold: the app is not running at all.
        app.terminate()
        pick("rack")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 8))
        XCTAssertTrue(app.staticTexts["GEOM"].waitForExistence(timeout: 8), "the terminal did not open from a cold launch")
    }
}

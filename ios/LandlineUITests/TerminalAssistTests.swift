import XCTest

/// Tap-to-move and find, on a session that is really attached. Needs the
/// harness daemon on 127.0.0.1:7788 (docs/SCREENSHOTS.md); skipped without it.
final class TerminalAssistUITests: XCTestCase {
    private func launchLive(_ extra: [String: String] = [:]) throws -> XCUIApplication {
        let up = (try? Data(contentsOf: URL(string: "http://127.0.0.1:7788/v1/sessions")!)) != nil
            || URLSession.shared.synchronousStatus("http://127.0.0.1:7788/v1/sessions") != nil
        try XCTSkipUnless(up, "no harness daemon on 7788")
        let app = XCUIApplication()
        app.launchEnvironment = ["LANDLINE_DEMO": "live", "LANDLINE_DEMO_ACCESS": "unlocked",
                                 "LANDLINE_DEMO_ENDPOINT": "studio.tail4f1a.ts.net@127.0.0.1:7788"]
            .merging(extra) { $1 }
        app.launch()
        XCTAssertTrue(app.staticTexts["GEOM"].waitForExistence(timeout: 15))
        sleep(3)
        return app
    }

    func testTapMovesTheCursor() throws {
        let app = try launchLive()
        let candidates = app.descendants(matching: .any).matching(NSPredicate(format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.scrollView.rawValue, XCUIElement.ElementType.textView.rawValue)).allElementsBoundByIndex
        guard let terminal = candidates.max(by: { $0.frame.height < $1.frame.height }) else {
            print("APP-DUMP\n" + app.debugDescription); return XCTFail("no terminal view")
        }
        print("TERMINAL \(terminal.elementType.rawValue) \(terminal.frame)")
        let frame = terminal.frame
        // The live run already has the keyboard up; one more tap here would
        // open the edit menu, and the next tap would only close it.
        app.typeText("clear\necho abcdefghij")
        // The phone's column count, from the geometry readout.
        let cols = 49.0
        let cell = frame.width / cols
        // Column 3 of row 0: the "c" of "echo".
        terminal.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: cell * 3.5, dy: cell * 0.9)).tap()
        sleep(1)
        app.typeText("Z")
        sleep(1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "after-tap"; shot.lifetime = .keepAlways; add(shot)

    }

    func testFindSearches() throws {
        // Opened by a debug hook: ⌘F needs a real keyboard (phone checklist).
        let app = try launchLive(["LANDLINE_DEMO_FIND": "1"])
        let field = app.textFields["find in the output"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "find did not open")
        field.typeText("abcdef")
        app.buttons["OLDER"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+/[0-9]+'")).firstMatch
            .waitForExistence(timeout: 5), "no match count")
        let found = XCTAttachment(screenshot: app.screenshot())
        found.name = "find"; found.lifetime = .keepAlways; add(found)
        XCTAssertTrue(app.buttons["IN TMUX"].exists)
        app.buttons["DONE"].tap()
    }
}

/// `landlined edit` from the phone's side. Needs the harness daemon and an
/// edit already waiting on it (`landlined edit <file>` run in the session);
/// skipped when none is.
final class FileEditorUITests: XCTestCase {
    func testAWaitingFileOpensAndSaves() throws {
        let app = XCUIApplication()
        app.launchEnvironment = ["LANDLINE_DEMO": "live", "LANDLINE_DEMO_ACCESS": "unlocked",
                                 "LANDLINE_DEMO_NOKEYBOARD": "1",
                                 "LANDLINE_DEMO_ENDPOINT": "studio.tail4f1a.ts.net@127.0.0.1:7788"]
        app.launch()
        let open = app.buttons["OPEN"]
        try XCTSkipUnless(open.waitForExistence(timeout: 20), "no edit waiting on the harness daemon")
        open.tap()
        let editor = app.textViews["file-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertTrue((editor.value as? String ?? "").contains("listen 80;"))
        editor.tap()
        app.typeText("# edited on the phone\n")
        XCTAssertTrue(app.staticTexts["EDITED / NOT SAVED"].waitForExistence(timeout: 5))
        app.buttons["SAVE"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10), "the editor did not close after saving")
    }
}

private extension URLSession {
    func synchronousStatus(_ url: String) -> Int? {
        var status: Int?
        let done = DispatchSemaphore(value: 0)
        dataTask(with: URL(string: url)!) { _, response, _ in
            status = (response as? HTTPURLResponse)?.statusCode
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 3)
        return status
    }
}

import XCTest
@testable import Landline

final class TerminalAssistTests: XCTestCase {
    private let right: [UInt8] = [0x1b, 0x5b, 0x43], left: [UInt8] = [0x1b, 0x5b, 0x44]

    func testTapMovesAlongTheCommandLine() {
        // $ git commit|  tap on "git": 10 left.
        XCTAssertEqual(TapToMove.arrows(cursorCol: 12, tapCol: 2, onCursorRow: true, lineEnd: 12, applicationCursor: false),
                       Array([[UInt8]](repeating: left, count: 10).joined()))
        // Past the end of what is typed it stops at the end.
        XCTAssertEqual(TapToMove.arrows(cursorCol: 2, tapCol: 40, onCursorRow: true, lineEnd: 8, applicationCursor: false),
                       Array([[UInt8]](repeating: right, count: 6).joined()))
        XCTAssertEqual(TapToMove.arrows(cursorCol: 2, tapCol: 9, onCursorRow: true, lineEnd: 9, applicationCursor: true)?.prefix(3),
                       [0x1b, 0x4f, 0x43])
    }

    func testTapDoesNothingWhereArrowsWouldMisfire() {
        XCTAssertNil(TapToMove.arrows(cursorCol: 12, tapCol: 2, onCursorRow: false, lineEnd: 12, applicationCursor: false))
        // Near the cursor the tap is SwiftTerm's edit menu.
        XCTAssertNil(TapToMove.arrows(cursorCol: 12, tapCol: 10, onCursorRow: true, lineEnd: 12, applicationCursor: false))
        // At the end already, tapping further right moves nothing.
        XCTAssertNil(TapToMove.arrows(cursorCol: 8, tapCol: 30, onCursorRow: true, lineEnd: 8, applicationCursor: false))
    }

    func testTmuxSearchKeys() {
        let keys = TmuxSearch.keys(for: "error 42", leader: 0x02)!
        XCTAssertEqual(keys.first, 0x02)
        XCTAssertEqual(String(decoding: keys.dropFirst(), as: UTF8.self),
                       ":copy-mode ; send-keys -X search-backward-text 'error 42'")
        for bad in ["", "it's", "a;b", "a\nb", "$(x)", "a\u{1b}b", String(repeating: "x", count: 201)] {
            XCTAssertNil(TmuxSearch.keys(for: bad, leader: 0x02), bad)
        }
    }
}

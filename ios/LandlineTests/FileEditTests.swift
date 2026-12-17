import XCTest
import UIKit
@testable import Landline

final class FileEditTests: XCTestCase {
    func testUntouchedGoesBackByteForByte() {
        for original in ["a\tb\r\nc\r\n", "no final newline", "mixed\r\nlines\n", "", "tab\there\n\n", "émoji 🙂\n"] {
            let buffer = EditBuffer(original)
            XCTAssertEqual(Array(buffer.saved(buffer.editable).utf8), Array(original.utf8), original)
        }
    }

    func testWindowsLineEndingsComeBack() {
        let buffer = EditBuffer("one\r\ntwo\r\n")
        XCTAssertTrue(buffer.crlf)
        XCTAssertEqual(buffer.editable, "one\ntwo\n")
        XCTAssertEqual(buffer.saved("one\ntwo\nthree\n"), "one\r\ntwo\r\nthree\r\n")
    }

    func testUnixAndMixedAreLeftAlone() {
        XCTAssertFalse(EditBuffer("a\nb\n").crlf)
        let mixed = EditBuffer("a\r\nb\n")
        XCTAssertFalse(mixed.crlf)
        XCTAssertEqual(mixed.saved("a\r\nb\nc\n"), "a\r\nb\nc\n")
    }

    /// What a real text view hands back after one change, around the change.
    @MainActor
    func testATextViewKeepsEverythingItDidNotTouch() {
        let nasty = "\u{FEFF}bom line\r\nunix line\nlone\rcr\ttab  trailing  \nsep\u{2028}here\nno final newline"
        let buffer = EditBuffer(nasty)
        let view = UITextView()
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.text = buffer.editable
        view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        view.insertText("!")
        let saved = buffer.saved(view.text)
        XCTAssertEqual(Array(saved.utf8), Array((nasty + "!").utf8))
    }

    func testEditDecodes() throws {
        let json = #"[{"id":"40da","name":"real.conf","bytes":25,"opened_at":1797548270}]"#
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let edits = try decoder.decode([HostEdit].self, from: Data(json.utf8))
        XCTAssertEqual(edits.first?.name, "real.conf")
        XCTAssertEqual(edits.first?.openedAt, 1797548270)
    }
}
